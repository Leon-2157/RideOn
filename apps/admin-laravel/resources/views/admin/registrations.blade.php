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
                @endphp
                <tr>
                    <td>
                        <strong>{{ $reg->user->name ?? ($payload['name'] ?? 'Pemohon') }}</strong><br>
                        <span class="muted">{{ $reg->user->email ?? '-' }} · {{ $reg->user->phone ?? '-' }}</span>
                    </td>
                    <td>
                        <span class="badge {{ $reg->applicant_role === 'DRIVER' ? 'badge-info' : ($reg->applicant_role === 'STORE' ? 'badge-purple' : 'badge-success') }}">
                            {{ $reg->applicant_role }}
                        </span>
                    </td>
                    <td style="font-size:12.5px;">
                        @if (!empty($payload['vehicle_plate']))
                            <div>Kendaraan: <strong>{{ $payload['vehicle_type'] ?? '' }} {{ $payload['vehicle_brand'] ?? '' }} ({{ $payload['vehicle_plate'] }})</strong></div>
                        @endif
                        @if (!empty($payload['store_name']))
                            <div>Warung: <strong>{{ $payload['store_name'] }}</strong> — {{ $payload['store_address'] ?? ($payload['address'] ?? '') }}</div>
                        @endif
                        <div style="margin-top:4px;display:flex;gap:8px;flex-wrap:wrap;">
                            @foreach (['ktp_photo_url' => 'Foto KTP', 'sim_photo_url' => 'Foto SIM', 'stnk_photo_url' => 'Foto STNK', 'banner_url' => 'Foto Toko', 'business_doc_url' => 'Dokumen Toko'] as $pKey => $pLabel)
                                @if (!empty($payload[$pKey]))
                                    <a href="{{ $backend->resolveMediaUrl($payload[$pKey]) }}" target="_blank" rel="noopener" style="color:var(--primary);font-weight:600;">[{{ $pLabel }}]</a>
                                @endif
                            @endforeach
                        </div>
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
