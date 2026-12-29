@extends('layouts.admin')

@section('title', 'Pendaftaran Mitra & Pelanggan')
@section('page_title', 'Pendaftaran Baru & Verifikasi Mitra')
@section('page_subtitle', 'Verifikasi dokumen KTP/SIM/STNK Driver, lokasi Mitra Toko, dan histori pendaftaran Customer')

@section('content')
<div class="tabs">
    @foreach (['ALL' => 'Semua (' . $counts['ALL'] . ')', 'DRIVER' => 'Driver (' . $counts['DRIVER'] . ')', 'STORE' => 'Toko (' . $counts['STORE'] . ')', 'CUSTOMER' => 'Customer (' . $counts['CUSTOMER'] . ')'] as $rKey => $rLabel)
        <a href="{{ route('admin.registrations', ['role' => $rKey, 'status' => $currentStatus]) }}"
           class="tab-pill {{ $currentRole === $rKey ? 'active' : '' }}">{{ $rLabel }}</a>
    @endforeach
</div>

<div class="card">
    <div class="card-header">
        <h2 class="card-title">Daftar Pendaftaran ({{ $registrations->total() }})</h2>
        <div style="display:flex;gap:6px;flex-wrap:wrap;">
            @foreach (['ALL' => 'Semua Status', 'PENDING' => 'Menunggu (' . $counts['PENDING'] . ')', 'APPROVED' => 'Disetujui', 'REJECTED' => 'Ditolak'] as $sKey => $sLabel)
                <a href="{{ route('admin.registrations', ['role' => $currentRole, 'status' => $sKey]) }}"
                   class="btn btn-sm {{ $currentStatus === $sKey ? 'btn-primary' : 'btn-outline' }}">{{ $sLabel }}</a>
            @endforeach
        </div>
    </div>

    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Pemohon</th>
                <th>Peran</th>
                <th>Detail &amp; Dokumen</th>
                <th>Status</th>
                <th>Waktu Daftar</th>
                <th>Keputusan Admin</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($registrations as $reg)
                @php
                    $payload = is_array($reg->payload_json) ? $reg->payload_json : (json_decode((string) $reg->payload_json, true) ?: []);
                    $driver = $reg->user?->driver;
                    $store = $reg->user?->store;

                    $pick = static function (string $key, $fallback = null) use ($payload) {
                        $v = $payload[$key] ?? null;
                        if (is_string($v)) {
                            $v = trim($v);
                        }
                        return ($v !== null && $v !== '') ? $v : $fallback;
                    };

                    $vehicleType = $pick('vehicle_type', $driver?->vehicle_type);
                    $vehicleBrand = $pick('vehicle_brand', $driver?->vehicle_brand);
                    $vehiclePlate = $pick('vehicle_plate', $driver?->vehicle_plate);
                    $ktpNumber = $pick('ktp_number', $reg->applicant_role === 'STORE' ? $store?->ktp_number : $driver?->ktp_number);
                    $simNumber = $pick('sim_number', $driver?->sim_number);
                    $area = $pick('area');

                    $storeName = $pick('store_name', $store?->store_name);
                    $storeCategory = $pick('category', $store?->category);
                    $storeAddress = $pick('store_address', $pick('address', $store?->address));
                    $storeDescription = $pick('description', $store?->description);
                    $openTime = $pick('open_time', $store?->open_time);
                    $closeTime = $pick('close_time', $store?->close_time);
                    $lat = $pick('lat', $store?->lat);
                    $lng = $pick('lng', $store?->lng);

                    $docMap = [];
                    if ($reg->applicant_role === 'DRIVER') {
                        $docMap = [
                            'Foto KTP' => $pick('ktp_photo_url', $driver?->ktp_photo_url),
                            'Foto SIM' => $pick('sim_photo_url', $driver?->sim_photo_url),
                            'Foto STNK' => $pick('stnk_photo_url', $driver?->stnk_photo_url),
                        ];
                    } elseif ($reg->applicant_role === 'STORE') {
                        $docMap = [
                            'Foto Toko' => $pick('banner_url', $store?->banner_url),
                            'Dokumen Usaha' => $pick('business_doc_url'),
                        ];
                    }
                    $uploadedDocs = array_filter($docMap, fn ($url) => !empty($url));
                @endphp
                <tr>
                    <td>
                        <strong>{{ $reg->user->name ?? ($payload['name'] ?? 'Pemohon') }}</strong><br>
                        <span class="muted">{{ $reg->user->email ?? ($payload['email'] ?? '-') }} · {{ $reg->user->phone ?? ($payload['phone'] ?? '-') }}</span>
                        @if (!empty($payload['source']))
                            <div style="margin-top:4px;"><span class="badge badge-info" style="font-size:10.5px;">Daftar via {{ strtoupper((string) $payload['source']) }}</span></div>
                        @endif
                    </td>
                    <td>
                        <span class="badge {{ $reg->applicant_role === 'DRIVER' ? 'badge-info' : ($reg->applicant_role === 'STORE' ? 'badge-purple' : 'badge-success') }}">
                            {{ $reg->applicant_role }}
                        </span>
                    </td>
                    <td style="font-size:12.5px;max-width:420px;">
                        @if ($reg->applicant_role === 'DRIVER')
                            @if ($vehicleType || $vehicleBrand || $vehiclePlate)
                                <div>Kendaraan: <strong>{{ trim(($vehicleType ?? '') . ' ' . ($vehicleBrand ?? '')) }}</strong> @if($vehiclePlate) ({{ $vehiclePlate }}) @endif</div>
                            @endif
                            @if ($ktpNumber || $simNumber)
                                <div class="muted" style="margin-top:2px;">
                                    @if ($ktpNumber) NIK/KTP: <strong>{{ $ktpNumber }}</strong> @endif
                                    @if ($ktpNumber && $simNumber) · @endif
                                    @if ($simNumber) No. SIM: <strong>{{ $simNumber }}</strong> @endif
                                </div>
                            @endif
                            @if ($area)
                                <div class="muted">Area: {{ $area }}</div>
                            @endif
                        @elseif ($reg->applicant_role === 'STORE')
                            @if ($storeName)
                                <div>
                                    Warung: <strong>{{ $storeName }}</strong>
                                    @if ($storeCategory)
                                        <span class="badge badge-purple" style="font-size:10.5px;margin-left:4px;">{{ $storeCategory }}</span>
                                    @endif
                                </div>
                            @endif
                            @if ($storeAddress)
                                <div class="muted" style="margin-top:2px;">{{ $storeAddress }}</div>
                            @endif
                            <div class="muted" style="margin-top:2px;">
                                @if ($ktpNumber) NIK Pemilik: <strong>{{ $ktpNumber }}</strong> @endif
                                @if ($openTime || $closeTime)
                                    @if ($ktpNumber) · @endif
                                    Jam: {{ $openTime ?? '08:00' }}–{{ $closeTime ?? '22:00' }}
                                @endif
                                @if ($lat && $lng)
                                    · <a href="https://www.google.com/maps?q={{ $lat }},{{ $lng }}" target="_blank" rel="noopener" style="color:var(--primary);font-weight:600;">Peta ({{ number_format((float) $lat, 4) }}, {{ number_format((float) $lng, 4) }})</a>
                                @endif
                            </div>
                            @if ($storeDescription)
                                <div class="muted" style="margin-top:2px;">{{ \Illuminate\Support\Str::limit($storeDescription, 120) }}</div>
                            @endif
                        @else
                            <div class="muted">Pelanggan terdaftar ({{ $payload['source'] ?? 'Email/WA' }})</div>
                        @endif

                        @if (!empty($uploadedDocs))
                            <div style="margin-top:8px;display:flex;gap:8px;flex-wrap:wrap;align-items:flex-start;">
                                @foreach ($uploadedDocs as $docLabel => $docUrl)
                                    @php
                                        $resolvedUrl = $backend->resolveMediaUrl($docUrl);
                                        $isPdf = str_ends_with(strtolower((string) $docUrl), '.pdf');
                                    @endphp
                                    <a href="{{ $resolvedUrl }}" target="_blank" rel="noopener" style="display:inline-flex;flex-direction:column;align-items:center;gap:3px;text-decoration:none;border:1px solid var(--border);border-radius:8px;padding:4px;background:#FAF9FF;">
                                        @if ($isPdf)
                                            <span style="padding:10px 8px;font-size:11px;font-weight:700;color:var(--primary);">PDF</span>
                                        @else
                                            <img src="{{ $resolvedUrl }}" alt="{{ $docLabel }}" style="width:72px;height:48px;object-fit:cover;border-radius:5px;display:block;">
                                        @endif
                                        <span style="font-size:10.5px;font-weight:600;color:var(--primary);">{{ $docLabel }}</span>
                                    </a>
                                @endforeach
                            </div>
                        @elseif ($reg->applicant_role !== 'CUSTOMER')
                            <div class="muted" style="margin-top:4px;font-size:11.5px;">Belum ada dokumen foto terlampir.</div>
                        @endif

                        @if ($reg->rejection_reason)
                            <div style="color:var(--danger);margin-top:4px;">Alasan tolak: {{ $reg->rejection_reason }}</div>
                        @endif
                    </td>
                    <td>
                        <span class="badge {{ $reg->status === 'APPROVED' ? 'badge-success' : ($reg->status === 'REJECTED' ? 'badge-danger' : 'badge-warn') }}">
                            {{ $reg->status }}
                        </span>
                    </td>
                    <td class="muted">{{ optional($reg->created_at)->format('d M Y H:i') }}</td>
                    <td>
                        @if ($reg->status === 'PENDING')
                            <form class="inline-form" method="POST" action="{{ route('admin.registrations.decide', $reg->id) }}">
                                @csrf
                                <input type="hidden" name="action" value="approve">
                                <button type="submit" class="btn btn-success btn-sm">Setujui</button>
                            </form>
                            <form class="inline-form" method="POST" action="{{ route('admin.registrations.decide', $reg->id) }}">
                                @csrf
                                <input type="hidden" name="action" value="reject">
                                <input type="hidden" name="reason" value="Dokumen belum lengkap / tidak sesuai verifikasi admin.">
                                <button type="submit" class="btn btn-danger btn-sm">Tolak</button>
                            </form>
                        @else
                            <span class="muted">Selesai direview</span>
                        @endif
                    </td>
                </tr>
            @empty
                <tr><td colspan="6" class="muted">Tidak ada data pendaftaran untuk filter ini.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>

    <div style="margin-top:16px;">{{ $registrations->links() }}</div>
</div>
@endsection
