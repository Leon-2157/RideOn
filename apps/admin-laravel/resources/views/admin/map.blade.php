@extends('layouts.admin')

@section('title', 'Peta Aktif')
@section('page_title', 'Peta Operasional Aktif (OpenStreetMap & Firebase RTDB)')
@section('page_subtitle', 'Pemantauan posisi GPS driver online, warung buka, dan titik jemput pesanan aktif di Lhokseumawe & Aceh Utara')

@push('head')
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" crossorigin="">
@endpush

@section('content')
<div class="card" style="margin-bottom: 16px;">
    <div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:12px;">
        <div style="display:flex;gap:10px;flex-wrap:wrap;align-items:center;">
            <span class="badge badge-success">● Driver Online</span>
            <span class="badge badge-purple">● Mitra Toko / Warung</span>
            <span class="badge badge-warn">● Pesanan Aktif</span>
            <span class="muted">Firebase Project: <strong>{{ $firebaseProjectId }}</strong></span>
        </div>
        <button type="button" id="btnRefreshMap" class="btn btn-outline btn-sm">Muat Ulang Titik</button>
    </div>
</div>

<div class="card" style="padding: 10px;">
    <div id="rideonMap" style="width: 100%; height: 540px; border-radius: 12px;"></div>
</div>
@endsection

@push('scripts')
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js" crossorigin=""></script>
<script>
(function () {
    const initialPoints = @json($points);
    const rtdbBase = @json($firebaseDbUrl);
    const mapUrl = @json(route('admin.map.json'));

    const map = L.map('rideonMap').setView([5.2041, 97.0638], 13);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
        maxZoom: 19,
        attribution: '&copy; OpenStreetMap contributors'
    }).addTo(map);

    const layerGroup = L.layerGroup().addTo(map);
    let dbPoints = initialPoints || [];
    let rtdbDrivers = {};

    function colorFor(pt) {
        if (pt.kind === 'driver') return pt.is_online ? '#16A34A' : '#94A3B8';
        if (pt.kind === 'store') return '#6B48FC';
        return '#D97706';
    }

    function renderMarkers() {
        layerGroup.clearLayers();
        const merged = dbPoints.map(pt => {
            if (pt.kind === 'driver' && rtdbDrivers[pt.id]) {
                const live = rtdbDrivers[pt.id];
                return Object.assign({}, pt, {
                    lat: Number(live.lat ?? pt.lat),
                    lng: Number(live.lng ?? pt.lng),
                    is_online: live.is_online !== undefined ? Boolean(live.is_online) : pt.is_online,
                    status: live.is_online ? 'Online (Live RTDB)' : 'Offline'
                });
            }
            return pt;
        });

        Object.keys(rtdbDrivers).forEach(driverId => {
            if (!merged.some(p => p.kind === 'driver' && String(p.id) === String(driverId))) {
                const live = rtdbDrivers[driverId];
                if (live && live.lat && live.lng) {
                    merged.push({
                        id: driverId,
                        name: live.name || ('Driver ' + String(driverId).slice(0, 6)),
                        kind: 'driver',
                        is_online: Boolean(live.is_online),
                        status: live.is_online ? 'Online (Live RTDB)' : 'Offline',
                        lat: Number(live.lat),
                        lng: Number(live.lng)
                    });
                }
            }
        });

        merged.forEach(pt => {
            if (!pt.lat || !pt.lng) return;
            const marker = L.circleMarker([pt.lat, pt.lng], {
                radius: pt.kind === 'driver' ? 9 : 8,
                fillColor: colorFor(pt),
                color: '#FFFFFF',
                weight: 2,
                fillOpacity: 0.92
            });
            marker.bindPopup(
                '<strong>' + pt.name + '</strong><br>' +
                'Tipe: ' + pt.kind.toUpperCase() + '<br>' +
                'Status: ' + (pt.status || '-') +
                (pt.vehicle_plate ? '<br>Plat: ' + pt.vehicle_plate : '')
            );
            marker.addTo(layerGroup);
        });
    }

    async function refreshFromLaravel() {
        try {
            const r = await fetch(mapUrl, { headers: { 'Accept': 'application/json' } });
            if (r.ok) {
                const j = await r.json();
                dbPoints = j.points || [];
                renderMarkers();
            }
        } catch (_) {}
    }

    async function refreshFromRtdb() {
        if (!rtdbBase) return;
        try {
            const r = await fetch(rtdbBase + '/driver_locations.json');
            if (r.ok) {
                const j = await r.json();
                if (j && typeof j === 'object') {
                    rtdbDrivers = j;
                    renderMarkers();
                }
            }
        } catch (_) {}
    }

    renderMarkers();
    refreshFromRtdb();
    setInterval(refreshFromLaravel, 10000);
    setInterval(refreshFromRtdb, 6000);
    document.getElementById('btnRefreshMap').addEventListener('click', () => {
        refreshFromLaravel();
        refreshFromRtdb();
    });
})();
</script>
@endpush
