@extends('layouts.admin')

@section('title', 'Peta Aktif')
@section('page_title', 'Peta Operasional Aktif (OpenStreetMap & Firebase RTDB)')
@section('page_subtitle', 'Pemantauan posisi GPS driver online, warung buka, dan titik jemput pesanan aktif di Lhokseumawe & Aceh Utara')

@push('head')
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" crossorigin="">
<style>
    .map-toolbar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        flex-wrap: wrap;
        gap: 12px;
    }
    .map-filters {
        display: flex;
        gap: 8px;
        flex-wrap: wrap;
        align-items: center;
    }
    .map-filter-btn {
        display: inline-flex;
        align-items: center;
        gap: 7px;
        padding: 6px 12px;
        border-radius: 999px;
        border: 1.5px solid transparent;
        font-size: 12.5px;
        font-weight: 700;
        cursor: pointer;
        background: #FFFFFF;
        transition: all 0.16s ease;
        user-select: none;
        line-height: 1.2;
    }
    .map-filter-btn svg {
        width: 15px;
        height: 15px;
        flex-shrink: 0;
    }
    .map-filter-btn .filter-count {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        min-width: 20px;
        height: 18px;
        padding: 0 5px;
        border-radius: 999px;
        font-size: 11px;
        font-weight: 800;
        background: rgba(255, 255, 255, 0.85);
    }
    .map-filter-btn.driver {
        background: #ECFDF5;
        border-color: #6EE7B7;
        color: #065F46;
    }
    .map-filter-btn.store {
        background: #EFEAFF;
        border-color: #C4B5FD;
        color: #5432E0;
    }
    .map-filter-btn.order {
        background: #FFFBEB;
        border-color: #FCD34D;
        color: #92400E;
    }
    .map-filter-btn.is-off {
        background: #F1F5F9 !important;
        border-color: #CBD5E1 !important;
        color: #64748B !important;
        opacity: 0.68;
    }
    .map-filter-btn.is-off .filter-count {
        background: #E2E8F0;
        color: #475569;
    }
    .map-filter-btn:hover {
        transform: translateY(-1px);
        box-shadow: 0 2px 6px rgba(15, 23, 42, 0.08);
    }
    .map-controls-right {
        display: flex;
        align-items: center;
        gap: 10px;
        flex-wrap: wrap;
    }
    .offline-toggle {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font-size: 12.5px;
        font-weight: 600;
        color: var(--muted);
        cursor: pointer;
        padding: 5px 10px;
        border-radius: 999px;
        border: 1px solid var(--border);
        background: #FAF9FF;
        user-select: none;
    }
    .offline-toggle input {
        width: auto;
        margin: 0;
        accent-color: var(--primary);
        cursor: pointer;
    }
    .offline-toggle.active {
        color: var(--ink);
        border-color: #94A3B8;
        background: #F1F5F9;
    }
    .map-meta-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        flex-wrap: wrap;
        gap: 8px;
        margin-top: 10px;
        padding-top: 10px;
        border-top: 1px solid #F0EDF9;
        font-size: 12px;
        color: var(--muted);
    }
    .rtdb-status-dot {
        display: inline-block;
        width: 8px;
        height: 8px;
        border-radius: 50%;
        background: #94A3B8;
        margin-right: 4px;
        vertical-align: middle;
    }
    .rtdb-status-dot.online {
        background: #10B981;
        box-shadow: 0 0 0 3px rgba(16, 185, 129, 0.2);
    }
    .rtdb-status-dot.error {
        background: #EF4444;
    }

    /* Custom SVG DivIcon markers */
    .rideon-marker-wrap {
        background: transparent;
        border: none;
        overflow: visible;
    }
    .rideon-marker-wrap:hover {
        z-index: 9999 !important;
    }
    .rideon-pin {
        position: relative;
        width: 38px;
        height: 46px;
        display: flex;
        align-items: flex-start;
        justify-content: center;
        filter: drop-shadow(0 3px 6px rgba(15, 23, 42, 0.34));
        transition: transform 0.16s ease;
    }
    .rideon-marker-wrap:hover .rideon-pin {
        transform: translateY(-2px) scale(1.06);
    }
    .rideon-pin-label {
        position: absolute;
        bottom: 100%;
        left: 50%;
        transform: translateX(-50%);
        margin-bottom: 3px;
        max-width: 120px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
        font-size: 11px;
        font-weight: 600;
        line-height: 1.2;
        padding: 2px 7px;
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.95);
        box-shadow: 0 2px 6px rgba(15, 23, 42, 0.14);
        pointer-events: auto;
        cursor: pointer;
    }
    .rideon-pin-label.is-driver {
        border: 1px solid #059669;
        color: #065F46;
    }
    .rideon-pin-label.is-store {
        border: 1px solid #6B48FC;
        color: #5432E0;
    }
    .rideon-marker-wrap:hover .rideon-pin-label {
        box-shadow: 0 3px 10px rgba(15, 23, 42, 0.22);
    }
    .rideon-pin svg.pin-svg {
        width: 38px;
        height: 46px;
        display: block;
    }
    .rideon-pin.is-offline {
        opacity: 0.78;
        filter: drop-shadow(0 2px 4px rgba(15, 23, 42, 0.22));
    }
    .rideon-pulse-ring {
        position: absolute;
        bottom: 2px;
        left: 50%;
        width: 14px;
        height: 14px;
        margin-left: -7px;
        border-radius: 50%;
        background: rgba(16, 185, 129, 0.38);
        animation: rideonPulse 1.9s ease-out infinite;
        pointer-events: none;
        z-index: -1;
    }
    .rideon-pin-dot {
        position: absolute;
        top: 1px;
        right: 1px;
        width: 11px;
        height: 11px;
        border-radius: 50%;
        background: #F59E0B;
        border: 2px solid #FFFFFF;
        box-shadow: 0 1px 3px rgba(15, 23, 42, 0.25);
    }
    @keyframes rideonPulse {
        0% {
            transform: scale(0.9);
            opacity: 0.85;
        }
        75% {
            transform: scale(2.8);
            opacity: 0;
        }
        100% {
            transform: scale(2.8);
            opacity: 0;
        }
    }

    /* Popup styling */
    .leaflet-popup-content-wrapper {
        border-radius: 14px;
        box-shadow: 0 10px 26px rgba(15, 23, 42, 0.16);
        padding: 0;
    }
    .leaflet-popup-content {
        margin: 0;
        min-width: 225px;
        max-width: 280px;
    }
    .rideon-popup {
        padding: 13px 15px;
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
        color: #17152B;
    }
    .rideon-popup-head {
        display: flex;
        align-items: flex-start;
        justify-content: space-between;
        gap: 8px;
        margin-bottom: 8px;
    }
    .rideon-popup-title {
        font-size: 14px;
        font-weight: 800;
        line-height: 1.25;
        color: #17152B;
    }
    .rideon-popup-badge {
        display: inline-block;
        padding: 2px 8px;
        border-radius: 999px;
        font-size: 10.5px;
        font-weight: 700;
        white-space: nowrap;
        flex-shrink: 0;
    }
    .rideon-popup-badge.driver-live { background: #DCFCE7; color: #166534; }
    .rideon-popup-badge.driver-busy { background: #FEF3C7; color: #92400E; }
    .rideon-popup-badge.store-open { background: #EFEAFF; color: #5432E0; }
    .rideon-popup-badge.order-active { background: #FFEDD5; color: #9A3412; }
    .rideon-popup-badge.offline { background: #E2E8F0; color: #475569; }
    .rideon-popup-row {
        font-size: 12px;
        color: #475569;
        margin-top: 4px;
        line-height: 1.35;
    }
    .rideon-popup-row strong {
        color: #1E293B;
        font-weight: 600;
    }
    .rideon-popup-meta {
        margin-top: 8px;
        padding-top: 7px;
        border-top: 1px solid #F1F5F9;
        font-size: 11px;
        color: #64748B;
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
    }
    .btn-refresh-spin svg {
        animation: rideonSpin 0.8s linear infinite;
    }
    @keyframes rideonSpin {
        from { transform: rotate(0deg); }
        to { transform: rotate(360deg); }
    }
</style>
@endpush

@section('content')
<div class="card" style="margin-bottom: 16px; padding: 14px 18px;">
    <div class="map-toolbar">
        <div class="map-filters" role="group" aria-label="Filter layer peta">
            <button type="button" id="filterDriverBtn" class="map-filter-btn driver" data-layer="driver" aria-pressed="true" title="Klik untuk menampilkan/menyembunyikan Driver Aktif">
                <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                    <path d="M19 7c0-1.1-.9-2-2-2h-3v2h3v2.65L13.52 14H10V9H6c-2.21 0-4 1.79-4 4v3h2c0 1.66 1.34 3 3 3s3-1.34 3-3h4.48L19 10.35V7zM7 17c-.55 0-1-.45-1-1h2c0 .55-.45 1-1 1z"/>
                    <path d="M5 6h5v2H5zm14 7c-1.66 0-3 1.34-3 3s1.34 3 3 3 3-1.34 3-3-1.34-3-3-3zm0 4c-.55 0-1-.45-1-1s.45-1 1-1 1 .45 1 1-.45 1-1 1z"/>
                </svg>
                <span>Driver Aktif</span>
                <span class="filter-count" id="countDriver">0</span>
            </button>

            <button type="button" id="filterStoreBtn" class="map-filter-btn store" data-layer="store" aria-pressed="true" title="Klik untuk menampilkan/menyembunyikan Toko Aktif">
                <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                    <path d="M20 4H4v2h16V4zm1 10v-2l-1-5H4l-1 5v2h1v6h10v-6h4v6h2v-6h1zm-9 4H6v-4h6v4z"/>
                </svg>
                <span>Toko Aktif</span>
                <span class="filter-count" id="countStore">0</span>
            </button>

            <button type="button" id="filterOrderBtn" class="map-filter-btn order" data-layer="order" aria-pressed="true" title="Klik untuk menampilkan/menyembunyikan Pesanan Aktif">
                <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                    <path d="M20 6h-3V4c0-1.1-.9-2-2-2H9c-1.1 0-2 .9-2 2v2H4c-1.1 0-2 .9-2 2v11c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V8c0-1.1-.9-2-2-2zM9 4h6v2H9V4zm11 15H4v-2h16v2zm0-5H4V8h3v2h2V8h6v2h2V8h3v6z"/>
                </svg>
                <span>Pesanan Aktif</span>
                <span class="filter-count" id="countOrder">0</span>
            </button>
        </div>

        <div class="map-controls-right">
            <label class="offline-toggle" id="offlineToggleWrap" title="Tampilkan driver offline/stale &amp; toko tutup">
                <input type="checkbox" id="toggleShowOffline">
                <span>Tampilkan Offline (<span id="countOffline">0</span>)</span>
            </label>

            <button type="button" id="btnRefreshMap" class="btn btn-outline btn-sm">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <path d="M21 12a9 9 0 1 1-2.64-6.36"/>
                    <polyline points="21 3 21 9 15 9"/>
                </svg>
                <span>Muat Ulang Titik</span>
            </button>
        </div>
    </div>

    <div class="map-meta-bar">
        <div>
            <span class="rtdb-status-dot" id="rtdbDot"></span>
            Firebase Project: <strong>{{ $firebaseProjectId }}</strong>
            <span id="rtdbStatusText" style="margin-left:6px;">(Menghubungkan...)</span>
        </div>
        <div>
            Update terakhir: <strong id="lastSyncText">-</strong> ·
            <span title="Driver dengan heartbeat lebih lama dari batas ini dianggap tidak aktif (stale)">Batas freshness driver: 10 menit</span>
        </div>
    </div>
</div>

<div class="card" style="padding: 10px;">
    <div id="rideonMap" style="width: 100%; height: 560px; border-radius: 12px;"></div>
</div>
@endsection

@push('scripts')
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js" crossorigin=""></script>
<script type="module">
    const initialPoints = @json($points);
    const rtdbBase = @json($firebaseDbUrl);
    const firebaseProjectId = @json($firebaseProjectId);
    const firebaseApiKey = @json($firebaseApiKey ?? '');
    const firebaseAuthDomain = @json($firebaseAuthDomain ?? '');
    const mapUrl = @json(route('admin.map.json'));

    const STALE_THRESHOLD_MS = 10 * 60 * 1000; // 10 menit freshness / heartbeat
    const OVERLAP_DISTANCE_DEG = 0.00018;      // ~20 meter radius deteksi tumpuk
    const OVERLAP_OFFSET_DEG = 0.00022;        // radial offset agar pin terpisah jelas
    const ANIMATION_DURATION_MS = 700;         // Durasi interpolasi linear marker (600-800ms)

    const map = L.map('rideonMap').setView([5.2041, 97.0638], 13);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
        maxZoom: 19,
        attribution: '&copy; OpenStreetMap contributors'
    }).addTo(map);

    const layers = {
        driver: L.layerGroup().addTo(map),
        store: L.layerGroup().addTo(map),
        order: L.layerGroup().addTo(map),
        offline: L.layerGroup() // Default OFF
    };

    const filterState = {
        driver: true,
        store: true,
        order: true,
        showOffline: false
    };

    // Referensi marker persisten per jenis & ID agar tidak berkedip / menutup popup
    const markerStores = {
        driver: new Map(),
        store: new Map(),
        order: new Map()
    };

    let dbPoints = Array.isArray(initialPoints) ? initialPoints : [];
    let rtdbDrivers = {};
    let rtdbLoaded = false;
    let rtdbFallbackTimer = null;
    let rtdbUsingLiveSdk = false;

    const btnRefresh = document.getElementById('btnRefreshMap');
    const toggleOffline = document.getElementById('toggleShowOffline');
    const offlineToggleWrap = document.getElementById('offlineToggleWrap');
    const rtdbDot = document.getElementById('rtdbDot');
    const rtdbStatusText = document.getElementById('rtdbStatusText');
    const lastSyncText = document.getElementById('lastSyncText');

    function setRtdbStatus(state, text) {
        rtdbDot.className = 'rtdb-status-dot' + (state ? ' ' + state : '');
        rtdbStatusText.textContent = text;
    }

    function escapeHtml(value) {
        if (value === null || value === undefined) return '';
        return String(value)
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;')
            .replace(/'/g, '&#039;');
    }

    function parseTimestampMs(raw) {
        if (raw === null || raw === undefined || raw === '') return null;
        if (typeof raw === 'number') {
            return raw < 1e12 ? raw * 1000 : raw;
        }
        const str = String(raw).trim();
        if (/^\d+$/.test(str)) {
            const num = Number(str);
            return num < 1e12 ? num * 1000 : num;
        }
        const parsed = Date.parse(str);
        return Number.isFinite(parsed) ? parsed : null;
    }

    function isFresh(tsMs) {
        if (tsMs === null) return true;
        return (Date.now() - tsMs) <= STALE_THRESHOLD_MS;
    }

    function formatUpdatedAt(raw) {
        const tsMs = parseTimestampMs(raw);
        if (tsMs === null) return 'Tidak diketahui';
        const diffSec = Math.max(0, Math.floor((Date.now() - tsMs) / 1000));
        let rel = '';
        if (diffSec < 60) {
            rel = 'Baru saja';
        } else if (diffSec < 3600) {
            rel = Math.floor(diffSec / 60) + ' mnt lalu';
        } else if (diffSec < 86400) {
            rel = Math.floor(diffSec / 3600) + ' jam lalu';
        } else {
            rel = Math.floor(diffSec / 86400) + ' hari lalu';
        }
        const d = new Date(tsMs);
        const hh = String(d.getHours()).padStart(2, '0');
        const mm = String(d.getMinutes()).padStart(2, '0');
        return rel + ' (' + hh + ':' + mm + ')';
    }

    function toValidCoord(lat, lng) {
        const nLat = Number(lat);
        const nLng = Number(lng);
        if (!Number.isFinite(nLat) || !Number.isFinite(nLng)) return null;
        if (nLat === 0 && nLng === 0) return null;
        if (Math.abs(nLat) > 90 || Math.abs(nLng) > 180) return null;
        return { lat: nLat, lng: nLng };
    }

    function innerIconSvg(kind) {
        if (kind === 'driver') {
            return '<path fill="#FFFFFF" transform="translate(8,7.5) scale(0.88)" d="M19 7c0-1.1-.9-2-2-2h-3v2h3v2.65L13.52 14H10V9H6c-2.21 0-4 1.79-4 4v3h2c0 1.66 1.34 3 3 3s3-1.34 3-3h4.48L19 10.35V7zM7 17c-.55 0-1-.45-1-1h2c0 .55-.45 1-1 1zM5 6h5v2H5zm14 7c-1.66 0-3 1.34-3 3s1.34 3 3 3 3-1.34 3-3-1.34-3-3-3zm0 4c-.55 0-1-.45-1-1s.45-1 1-1 1 .45 1 1-.45 1-1 1z"/>';
        }
        if (kind === 'store') {
            return '<path fill="#FFFFFF" transform="translate(8.4,7.5) scale(0.88)" d="M20 4H4v2h16V4zm1 10v-2l-1-5H4l-1 5v2h1v6h10v-6h4v6h2v-6h1zm-9 4H6v-4h6v4z"/>';
        }
        return '<path fill="#FFFFFF" transform="translate(8.4,7.5) scale(0.88)" d="M20 6h-3V4c0-1.1-.9-2-2-2H9c-1.1 0-2 .9-2 2v2H4c-1.1 0-2 .9-2 2v11c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V8c0-1.1-.9-2-2-2zM9 4h6v2H9V4zm11 15H4v-2h16v2zm0-5H4V8h3v2h2V8h6v2h2V8h3v6z"/>';
    }

    function getIconKey(pt) {
        const showLabel = (pt.kind === 'driver' || pt.kind === 'store') && Boolean(pt.is_active);
        const labelKey = showLabel ? String(pt.name || '') : '';
        return pt.kind + '|' + (pt.is_active ? '1' : '0') + '|' + (pt.is_delivering ? '1' : '0') + '|' + labelKey;
    }

    function createPinIcon(pt) {
        let pinColor = '#94A3B8';
        let strokeColor = '#FFFFFF';
        let isOffline = !pt.is_active;
        let showPulse = false;
        let showBusyDot = false;
        let labelHtml = '';

        if (pt.kind === 'driver') {
            if (pt.is_active) {
                pinColor = '#10B981'; // Emerald
                showPulse = true;
                showBusyDot = Boolean(pt.is_delivering);
                const driverName = pt.name ? String(pt.name).trim() : '';
                if (driverName) {
                    const safeName = escapeHtml(driverName);
                    labelHtml = '<span class="rideon-pin-label is-driver" title="' + safeName + '">' + safeName + '</span>';
                }
            }
        } else if (pt.kind === 'store') {
            if (pt.is_active) {
                pinColor = '#6B48FC'; // RideOn Purple
                const storeName = pt.name ? String(pt.name).trim() : '';
                if (storeName) {
                    const safeName = escapeHtml(storeName);
                    labelHtml = '<span class="rideon-pin-label is-store" title="' + safeName + '">' + safeName + '</span>';
                }
            }
        } else {
            pinColor = '#F59E0B'; // Amber
            isOffline = false;
        }

        const html =
            '<div class="rideon-pin' + (isOffline ? ' is-offline' : '') + '">' +
                labelHtml +
                (showPulse ? '<span class="rideon-pulse-ring"></span>' : '') +
                (showBusyDot ? '<span class="rideon-pin-dot" title="Sedang Mengantar"></span>' : '') +
                '<svg class="pin-svg" viewBox="0 0 38 46" xmlns="http://www.w3.org/2000/svg">' +
                    '<path d="M19 2C9.6 2 2 9.5 2 18.8 2 30.1 19 44 19 44s17-13.9 17-25.2C36 9.5 28.4 2 19 2z" fill="' + pinColor + '" stroke="' + strokeColor + '" stroke-width="2.2" stroke-linejoin="round"/>' +
                    innerIconSvg(pt.kind) +
                '</svg>' +
            '</div>';

        return L.divIcon({
            className: 'rideon-marker-wrap',
            html: html,
            iconSize: [38, 46],
            iconAnchor: [19, 44],
            popupAnchor: [0, labelHtml ? -64 : -40]
        });
    }

    function buildPopupHtml(pt) {
        if (pt.kind === 'driver') {
            const badgeClass = !pt.is_active
                ? 'offline'
                : (pt.is_delivering ? 'driver-busy' : 'driver-live');
            const badgeText = !pt.is_active
                ? (pt.is_stale ? 'Stale / Offline' : 'Offline')
                : (pt.is_delivering ? 'Sedang Mengantar' : 'Online / Standby');

            const vehicleParts = [];
            if (pt.vehicle_type) vehicleParts.push(pt.vehicle_type);
            if (pt.vehicle_brand) vehicleParts.push(pt.vehicle_brand);
            if (pt.vehicle_color) vehicleParts.push(pt.vehicle_color);
            const vehicleInfo = vehicleParts.length ? vehicleParts.join(' · ') : '-';

            let orderRow = '';
            if (pt.active_order_code) {
                orderRow = '<div class="rideon-popup-row">Pesanan: <strong>' +
                    escapeHtml(pt.active_order_code) +
                    (pt.active_service_type ? ' (' + escapeHtml(pt.active_service_type) + ')' : '') +
                    '</strong></div>';
            }

            return (
                '<div class="rideon-popup">' +
                    '<div class="rideon-popup-head">' +
                        '<div class="rideon-popup-title">' + escapeHtml(pt.name) + '</div>' +
                        '<span class="rideon-popup-badge ' + badgeClass + '">' + escapeHtml(badgeText) + '</span>' +
                    '</div>' +
                    '<div class="rideon-popup-row">Kendaraan: <strong>' + escapeHtml(vehicleInfo) + '</strong></div>' +
                    (pt.vehicle_plate ? '<div class="rideon-popup-row">Plat Nomor: <strong>' + escapeHtml(pt.vehicle_plate) + '</strong></div>' : '') +
                    orderRow +
                    '<div class="rideon-popup-meta">' +
                        '<span>Update: ' + escapeHtml(formatUpdatedAt(pt.updated_at)) + '</span>' +
                        (pt.rating ? '<span>★ ' + Number(pt.rating).toFixed(1) + '</span>' : '') +
                    '</div>' +
                '</div>'
            );
        }

        if (pt.kind === 'store') {
            const badgeClass = pt.is_active ? 'store-open' : 'offline';
            const badgeText = pt.is_active ? 'Buka' : 'Tutup';
            const hours = (pt.open_time || pt.close_time)
                ? (pt.open_time || '?') + ' – ' + (pt.close_time || '?')
                : '-';
            const shortAddress = pt.address
                ? (String(pt.address).length > 80 ? String(pt.address).slice(0, 77) + '...' : String(pt.address))
                : '-';

            return (
                '<div class="rideon-popup">' +
                    '<div class="rideon-popup-head">' +
                        '<div class="rideon-popup-title">' + escapeHtml(pt.name) + '</div>' +
                        '<span class="rideon-popup-badge ' + badgeClass + '">' + escapeHtml(badgeText) + '</span>' +
                    '</div>' +
                    (pt.category ? '<div class="rideon-popup-row">Kategori: <strong>' + escapeHtml(pt.category) + '</strong></div>' : '') +
                    '<div class="rideon-popup-row">Alamat: <strong>' + escapeHtml(shortAddress) + '</strong></div>' +
                    '<div class="rideon-popup-row">Jam Buka: <strong>' + escapeHtml(hours) + '</strong></div>' +
                    '<div class="rideon-popup-meta">' +
                        '<span>Terverifikasi</span>' +
                        (pt.rating ? '<span>★ ' + Number(pt.rating).toFixed(1) + '</span>' : '') +
                    '</div>' +
                '</div>'
            );
        }

        const shortOrderAddress = pt.address
            ? (String(pt.address).length > 80 ? String(pt.address).slice(0, 77) + '...' : String(pt.address))
            : '-';

        return (
            '<div class="rideon-popup">' +
                '<div class="rideon-popup-head">' +
                    '<div class="rideon-popup-title">' + escapeHtml(pt.order_code || pt.name) + '</div>' +
                    '<span class="rideon-popup-badge order-active">' + escapeHtml(pt.status || 'AKTIF') + '</span>' +
                '</div>' +
                (pt.service_type ? '<div class="rideon-popup-row">Layanan: <strong>' + escapeHtml(pt.service_type) + '</strong></div>' : '') +
                (pt.customer_name ? '<div class="rideon-popup-row">Pelanggan: <strong>' + escapeHtml(pt.customer_name) + '</strong></div>' : '') +
                '<div class="rideon-popup-row">Jemput: <strong>' + escapeHtml(shortOrderAddress) + '</strong></div>' +
            '</div>'
        );
    }

    function applyOverlapOffsets(points) {
        const result = points.map(pt => Object.assign({}, pt, { displayLat: pt.lat, displayLng: pt.lng }));
        const visited = new Array(result.length).fill(false);

        for (let i = 0; i < result.length; i++) {
            if (visited[i]) continue;
            const cluster = [i];
            visited[i] = true;

            for (let j = i + 1; j < result.length; j++) {
                if (visited[j]) continue;
                const dLat = Math.abs(result[i].lat - result[j].lat);
                const dLng = Math.abs(result[i].lng - result[j].lng);
                if (dLat < OVERLAP_DISTANCE_DEG && dLng < OVERLAP_DISTANCE_DEG) {
                    cluster.push(j);
                    visited[j] = true;
                }
            }

            if (cluster.length > 1) {
                const centerLat = cluster.reduce((sum, idx) => sum + result[idx].lat, 0) / cluster.length;
                const centerLng = cluster.reduce((sum, idx) => sum + result[idx].lng, 0) / cluster.length;
                const radius = OVERLAP_OFFSET_DEG * (cluster.length > 4 ? 1.25 : 1);

                cluster.forEach((idx, k) => {
                    const angle = (2 * Math.PI * k) / cluster.length - Math.PI / 2;
                    result[idx].displayLat = centerLat + radius * Math.sin(angle);
                    result[idx].displayLng = centerLng + radius * Math.cos(angle);
                });
            }
        }

        return result;
    }

    function mergePoints() {
        const merged = [];
        const seenDriverIds = new Set();

        dbPoints.forEach(pt => {
            if (pt.kind === 'driver') {
                const dId = String(pt.id);
                seenDriverIds.add(dId);
                const live = rtdbDrivers && rtdbDrivers[dId] ? rtdbDrivers[dId] : null;

                if (live && typeof live === 'object') {
                    const coord = toValidCoord(live.lat ?? pt.lat, live.lng ?? pt.lng);
                    if (!coord) return;
                    const rawTs = live.updated_at ?? live.last_updated ?? live.timestamp ?? pt.updated_at ?? null;
                    const tsMs = parseTimestampMs(rawTs);
                    const fresh = isFresh(tsMs);
                    const onlineFlag = live.is_online !== undefined ? Boolean(live.is_online) : Boolean(pt.is_online);
                    const isActive = onlineFlag && fresh;

                    merged.push(Object.assign({}, pt, {
                        lat: coord.lat,
                        lng: coord.lng,
                        name: live.name || pt.name,
                        vehicle_type: live.vehicle_type || pt.vehicle_type,
                        vehicle_plate: live.vehicle_plate || pt.vehicle_plate,
                        updated_at: rawTs,
                        is_online: onlineFlag,
                        is_stale: onlineFlag && !fresh,
                        is_active: isActive,
                        source: 'rtdb'
                    }));
                } else {
                    const coord = toValidCoord(pt.lat, pt.lng);
                    if (!coord) return;
                    const tsMs = parseTimestampMs(pt.updated_at);
                    const fresh = isFresh(tsMs);
                    // Jika RTDB aktif dan driver tidak ada di /driver_locations, anggap offline kecuali DB heartbeat sangat fresh
                    const onlineFlag = Boolean(pt.is_online);
                    const isActive = onlineFlag && fresh && (!rtdbLoaded || tsMs !== null);

                    merged.push(Object.assign({}, pt, {
                        lat: coord.lat,
                        lng: coord.lng,
                        is_stale: onlineFlag && !fresh,
                        is_active: isActive,
                        source: 'db'
                    }));
                }
                return;
            }

            if (pt.kind === 'store') {
                const coord = toValidCoord(pt.lat, pt.lng);
                if (!coord) return;
                const isVerified = pt.is_verified !== undefined ? Boolean(pt.is_verified) : true;
                const isActive = Boolean(pt.is_open) && isVerified;
                merged.push(Object.assign({}, pt, {
                    lat: coord.lat,
                    lng: coord.lng,
                    is_active: isActive
                }));
                return;
            }

            // Pesanan aktif
            const coord = toValidCoord(pt.lat, pt.lng);
            if (!coord) return;
            merged.push(Object.assign({}, pt, {
                lat: coord.lat,
                lng: coord.lng,
                is_active: true
            }));
        });

        // Tambahkan driver yang hanya ada di Firebase RTDB
        if (rtdbDrivers && typeof rtdbDrivers === 'object') {
            Object.keys(rtdbDrivers).forEach(driverId => {
                if (seenDriverIds.has(String(driverId))) return;
                const live = rtdbDrivers[driverId];
                if (!live || typeof live !== 'object') return;
                const coord = toValidCoord(live.lat, live.lng);
                if (!coord) return;

                const rawTs = live.updated_at ?? live.last_updated ?? live.timestamp ?? null;
                const tsMs = parseTimestampMs(rawTs);
                const fresh = isFresh(tsMs);
                const onlineFlag = live.is_online !== undefined ? Boolean(live.is_online) : true;
                const isActive = onlineFlag && fresh;

                merged.push({
                    id: driverId,
                    name: live.name || ('Driver ' + String(driverId).slice(0, 6)),
                    kind: 'driver',
                    vehicle_type: live.vehicle_type || null,
                    vehicle_brand: live.vehicle_brand || null,
                    vehicle_plate: live.vehicle_plate || null,
                    is_online: onlineFlag,
                    is_stale: onlineFlag && !fresh,
                    is_delivering: false,
                    is_active: isActive,
                    updated_at: rawTs,
                    lat: coord.lat,
                    lng: coord.lng,
                    source: 'rtdb'
                });
            });
        }

        return merged;
    }

    function syncLayerVisibility() {
        ['driver', 'store', 'order'].forEach(key => {
            if (filterState[key]) {
                if (!map.hasLayer(layers[key])) map.addLayer(layers[key]);
            } else {
                if (map.hasLayer(layers[key])) map.removeLayer(layers[key]);
            }
        });

        if (filterState.showOffline) {
            if (!map.hasLayer(layers.offline)) map.addLayer(layers.offline);
        } else {
            if (map.hasLayer(layers.offline)) map.removeLayer(layers.offline);
        }
    }

    // Animasi interpolasi linear mulus menggunakan requestAnimationFrame (600-800ms)
    function animateMarkerTo(entry, targetLat, targetLng, durationMs = ANIMATION_DURATION_MS) {
        if (entry.animFrameId !== null) {
            cancelAnimationFrame(entry.animFrameId);
            entry.animFrameId = null;
        }

        const current = entry.marker.getLatLng();
        const startLat = current.lat;
        const startLng = current.lng;
        const dLat = targetLat - startLat;
        const dLng = targetLng - startLng;

        // Jika perpindahan tidak signifikan, langsung snap
        if (Math.abs(dLat) < 1e-7 && Math.abs(dLng) < 1e-7) {
            entry.marker.setLatLng([targetLat, targetLng]);
            entry.targetLat = targetLat;
            entry.targetLng = targetLng;
            return;
        }

        entry.targetLat = targetLat;
        entry.targetLng = targetLng;
        const startTime = performance.now();

        function step(now) {
            const elapsed = now - startTime;
            const t = Math.min(1, elapsed / durationMs);
            const nextLat = startLat + dLat * t;
            const nextLng = startLng + dLng * t;

            entry.marker.setLatLng([nextLat, nextLng]);

            if (t < 1) {
                entry.animFrameId = requestAnimationFrame(step);
            } else {
                entry.animFrameId = null;
            }
        }

        entry.animFrameId = requestAnimationFrame(step);
    }

    function updatePopupInPlace(marker, html) {
        const popup = marker.getPopup();
        if (!popup) {
            marker.bindPopup(html);
            return;
        }
        if (popup.getContent() !== html) {
            popup.setContent(html);
            if (popup.isOpen()) {
                popup.update();
            }
        }
    }

    function removeEntry(store, id) {
        const entry = store.get(id);
        if (!entry) return;
        if (entry.animFrameId !== null) {
            cancelAnimationFrame(entry.animFrameId);
            entry.animFrameId = null;
        }
        if (entry.layer && entry.layer.hasLayer(entry.marker)) {
            entry.layer.removeLayer(entry.marker);
        }
        store.delete(id);
    }

    function syncMarkers() {
        const allPoints = mergePoints();
        let activeDrivers = 0;
        let activeStores = 0;
        let activeOrders = 0;
        let offlineCount = 0;

        // Hitung counter real-time & pilih titik yang perlu ditampilkan untuk offset calculation
        const visibleForLayout = [];
        allPoints.forEach(pt => {
            if (pt.is_active) {
                if (pt.kind === 'driver') {
                    activeDrivers++;
                    if (filterState.driver) visibleForLayout.push(pt);
                } else if (pt.kind === 'store') {
                    activeStores++;
                    if (filterState.store) visibleForLayout.push(pt);
                } else {
                    activeOrders++;
                    if (filterState.order) visibleForLayout.push(pt);
                }
            } else {
                offlineCount++;
                if (filterState.showOffline) visibleForLayout.push(pt);
            }
        });

        document.getElementById('countDriver').textContent = String(activeDrivers);
        document.getElementById('countStore').textContent = String(activeStores);
        document.getElementById('countOrder').textContent = String(activeOrders);
        document.getElementById('countOffline').textContent = String(offlineCount);

        const positioned = applyOverlapOffsets(visibleForLayout);
        const seenIds = {
            driver: new Set(),
            store: new Set(),
            order: new Set()
        };

        positioned.forEach(pt => {
            const kind = pt.kind === 'driver' ? 'driver' : (pt.kind === 'store' ? 'store' : 'order');
            const id = String(pt.id);
            const store = markerStores[kind];
            seenIds[kind].add(id);

            let zIndex = 400;
            let targetLayer = layers.store;

            if (!pt.is_active) {
                zIndex = 100;
                targetLayer = layers.offline;
            } else if (kind === 'driver') {
                zIndex = pt.is_delivering ? 700 : 600;
                targetLayer = layers.driver;
            } else if (kind === 'order') {
                zIndex = 500;
                targetLayer = layers.order;
            } else {
                zIndex = 400;
                targetLayer = layers.store;
            }

            const iconKey = getIconKey(pt);
            const popupHtml = buildPopupHtml(pt);
            const existing = store.get(id);

            if (existing) {
                // Pindahkan layer bila status aktif <-> offline berubah tanpa menghapus objek marker
                if (existing.layer !== targetLayer) {
                    if (existing.layer && existing.layer.hasLayer(existing.marker)) {
                        existing.layer.removeLayer(existing.marker);
                    }
                    targetLayer.addLayer(existing.marker);
                    existing.layer = targetLayer;
                }

                // Perbarui ikon hanya jika status visual berubah (mencegah flicker)
                if (existing.iconKey !== iconKey) {
                    existing.marker.setIcon(createPinIcon(pt));
                    existing.iconKey = iconKey;
                }

                if (existing.zIndex !== zIndex) {
                    existing.marker.setZIndexOffset(zIndex);
                    existing.zIndex = zIndex;
                }

                // Animasikan perpindahan koordinat secara mulus untuk driver
                if (kind === 'driver') {
                    if (existing.targetLat !== pt.displayLat || existing.targetLng !== pt.displayLng) {
                        animateMarkerTo(existing, pt.displayLat, pt.displayLng, ANIMATION_DURATION_MS);
                    }
                } else {
                    if (existing.targetLat !== pt.displayLat || existing.targetLng !== pt.displayLng) {
                        existing.marker.setLatLng([pt.displayLat, pt.displayLng]);
                        existing.targetLat = pt.displayLat;
                        existing.targetLng = pt.displayLng;
                    }
                }

                // Perbarui isi popup tanpa menutup popup yang sedang dibuka admin
                updatePopupInPlace(existing.marker, popupHtml);
            } else {
                const marker = L.marker([pt.displayLat, pt.displayLng], {
                    icon: createPinIcon(pt),
                    zIndexOffset: zIndex,
                    riseOnHover: true
                });
                marker.bindPopup(popupHtml);
                marker.addTo(targetLayer);

                store.set(id, {
                    marker: marker,
                    layer: targetLayer,
                    iconKey: iconKey,
                    zIndex: zIndex,
                    targetLat: pt.displayLat,
                    targetLng: pt.displayLng,
                    animFrameId: null
                });
            }
        });

        // Hapus marker yang sudah tidak ada di daftar visible (offline / terfilter / terhapus)
        ['driver', 'store', 'order'].forEach(kind => {
            const store = markerStores[kind];
            const activeSet = seenIds[kind];
            for (const id of Array.from(store.keys())) {
                if (!activeSet.has(id)) {
                    removeEntry(store, id);
                }
            }
        });

        syncLayerVisibility();
    }

    function updateSyncClock() {
        const now = new Date();
        const hh = String(now.getHours()).padStart(2, '0');
        const mm = String(now.getMinutes()).padStart(2, '0');
        const ss = String(now.getSeconds()).padStart(2, '0');
        lastSyncText.textContent = hh + ':' + mm + ':' + ss;
    }

    async function refreshFromLaravel() {
        try {
            const r = await fetch(mapUrl, { headers: { 'Accept': 'application/json' } });
            if (r.ok) {
                const j = await r.json();
                dbPoints = Array.isArray(j.points) ? j.points : [];
                syncMarkers();
                updateSyncClock();
            }
        } catch (err) {
            console.warn('RideOn Map: gagal memuat titik dari Laravel', err);
        }
    }

    async function refreshFromRtdbRest() {
        if (!rtdbBase) {
            setRtdbStatus('error', '(URL RTDB tidak dikonfigurasi)');
            return;
        }
        try {
            const r = await fetch(rtdbBase + '/driver_locations.json');
            if (r.ok) {
                const j = await r.json();
                rtdbDrivers = (j && typeof j === 'object') ? j : {};
                rtdbLoaded = true;
                if (!rtdbUsingLiveSdk) {
                    setRtdbStatus('online', '(Sinkron REST fallback)');
                }
                syncMarkers();
                updateSyncClock();
            } else {
                setRtdbStatus('error', '(HTTP ' + r.status + ')');
            }
        } catch (err) {
            setRtdbStatus('error', '(Tidak terjangkau)');
            console.warn('RideOn Map: gagal membaca Firebase RTDB REST', err);
        }
    }

    function startRestFallback() {
        if (rtdbFallbackTimer !== null) return;
        refreshFromRtdbRest();
        rtdbFallbackTimer = setInterval(refreshFromRtdbRest, 6000);
    }

    function stopRestFallback() {
        if (rtdbFallbackTimer !== null) {
            clearInterval(rtdbFallbackTimer);
            rtdbFallbackTimer = null;
        }
    }

    async function startFirebaseLiveListeners() {
        if (!rtdbBase) {
            setRtdbStatus('error', '(URL RTDB tidak dikonfigurasi)');
            return;
        }

        try {
            const [{ initializeApp, getApps }, { getDatabase, ref, onValue, onChildAdded, onChildChanged, onChildRemoved }] = await Promise.all([
                import('https://www.gstatic.com/firebasejs/10.14.1/firebase-app.js'),
                import('https://www.gstatic.com/firebasejs/10.14.1/firebase-database.js')
            ]);

            const firebaseConfig = {
                projectId: firebaseProjectId,
                databaseURL: rtdbBase
            };
            if (firebaseApiKey) firebaseConfig.apiKey = firebaseApiKey;
            if (firebaseAuthDomain) firebaseConfig.authDomain = firebaseAuthDomain;

            const app = getApps().length ? getApps()[0] : initializeApp(firebaseConfig);
            const db = getDatabase(app);
            const locationsRef = ref(db, 'driver_locations');
            const connectedRef = ref(db, '.info/connected');

            onValue(connectedRef, (snap) => {
                if (snap.val() === true) {
                    rtdbUsingLiveSdk = true;
                    stopRestFallback();
                    setRtdbStatus('online', '(Terhubung live RTDB)');
                } else if (rtdbLoaded) {
                    setRtdbStatus('', '(Menyambung ulang...)');
                }
            });

            // Load awal sekali agar daftar driver_locations segera lengkap
            onValue(locationsRef, (snap) => {
                const val = snap.val();
                rtdbDrivers = (val && typeof val === 'object') ? val : {};
                rtdbLoaded = true;
                syncMarkers();
                updateSyncClock();
            }, (err) => {
                console.warn('RideOn Map: Firebase RTDB onValue error, beralih ke fallback REST', err);
                rtdbUsingLiveSdk = false;
                setRtdbStatus('error', '(Mode fallback REST)');
                startRestFallback();
            }, { onlyOnce: true });

            // Update incremental real-time saat driver baru muncul, berubah koordinat, atau dihapus
            onChildAdded(locationsRef, (snap) => {
                const key = snap.key;
                const val = snap.val();
                if (!key || !val || typeof val !== 'object') return;
                rtdbDrivers[key] = val;
                rtdbLoaded = true;
                syncMarkers();
                updateSyncClock();
            });

            onChildChanged(locationsRef, (snap) => {
                const key = snap.key;
                const val = snap.val();
                if (!key || !val || typeof val !== 'object') return;
                rtdbDrivers[key] = val;
                rtdbLoaded = true;
                syncMarkers();
                updateSyncClock();
            });

            onChildRemoved(locationsRef, (snap) => {
                const key = snap.key;
                if (!key) return;
                delete rtdbDrivers[key];
                syncMarkers();
                updateSyncClock();
            });
        } catch (err) {
            console.warn('RideOn Map: gagal memuat Firebase JS SDK, beralih ke fallback REST', err);
            rtdbUsingLiveSdk = false;
            startRestFallback();
        }
    }

    // Event listener tombol filter badge
    document.querySelectorAll('.map-filter-btn').forEach(btn => {
        btn.addEventListener('click', () => {
            const key = btn.dataset.layer;
            if (!key || !(key in filterState)) return;
            filterState[key] = !filterState[key];
            btn.classList.toggle('is-off', !filterState[key]);
            btn.setAttribute('aria-pressed', String(filterState[key]));
            syncMarkers();
        });
    });

    // Event listener toggle offline (default OFF)
    toggleOffline.addEventListener('change', () => {
        filterState.showOffline = toggleOffline.checked;
        offlineToggleWrap.classList.toggle('active', filterState.showOffline);
        syncMarkers();
    });

    // Tombol Muat Ulang Titik
    btnRefresh.addEventListener('click', async () => {
        btnRefresh.disabled = true;
        btnRefresh.classList.add('btn-refresh-spin');
        try {
            await Promise.all([refreshFromLaravel(), refreshFromRtdbRest()]);
        } finally {
            btnRefresh.disabled = false;
            btnRefresh.classList.remove('btn-refresh-spin');
        }
    });

    syncMarkers();
    updateSyncClock();
    startFirebaseLiveListeners();
    setInterval(refreshFromLaravel, 15000);
    // Evaluasi berkala batas freshness 10 menit agar driver stale otomatis pindah ke offline
    setInterval(syncMarkers, 30000);
</script>
@endpush
