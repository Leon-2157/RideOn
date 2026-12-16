@extends('layouts.admin')

@section('title', 'Ringkasan Eksekutif')
@section('page_title', 'Ringkasan Eksekutif')
@section('page_subtitle', 'Statistik real-time database MySQL rideon_db untuk Lhokseumawe & Aceh Utara')

@section('content')
<div class="grid grid-4" style="margin-bottom: 20px;">
    <div class="card">
        <div class="kpi-label">Total Pesanan</div>
        <div class="kpi-value">{{ number_format($metrics['total_orders']) }}</div>
        <div class="kpi-sub">{{ $metrics['active_orders'] }} aktif · {{ $metrics['completed_orders'] }} selesai</div>
    </div>
    <div class="card">
        <div class="kpi-label">Pendapatan Komisi (5%:5%)</div>
        <div class="kpi-value">Rp {{ number_format($metrics['platform_revenue'], 0, ',', '.') }}</div>
        <div class="kpi-sub">GMV Selesai: Rp {{ number_format($metrics['gmv_completed'], 0, ',', '.') }}</div>
    </div>
    <div class="card">
        <div class="kpi-label">Mitra Driver &amp; Toko</div>
        <div class="kpi-value">{{ $metrics['online_drivers'] }} / {{ $metrics['total_drivers'] }} Driver</div>
        <div class="kpi-sub">{{ $metrics['open_stores'] }} dari {{ $metrics['total_stores'] }} warung sedang buka</div>
    </div>
    <div class="card">
        <div class="kpi-label">Antrian Tindakan Admin</div>
        <div class="kpi-value">{{ $metrics['pending_registrations'] + $metrics['pending_withdrawals'] + $metrics['pending_talangan'] }}</div>
        <div class="kpi-sub">{{ $metrics['pending_registrations'] }} daftar · {{ $metrics['pending_withdrawals'] }} withdraw · {{ $metrics['open_tickets'] }} tiket CS</div>
    </div>
</div>

<div class="card" style="margin-bottom: 20px;">
    <div class="card-header">
        <div>
            <h2 class="card-title">Ringkasan AI Eksekutif</h2>
            <span class="muted">Analisis cepat performa operasional harian dari data MySQL</span>
        </div>
        <form method="POST" action="{{ route('admin.ai.summary') }}">
            @csrf
            <button type="submit" class="btn btn-primary btn-sm">Buat Ringkasan AI</button>
        </form>
    </div>
    @if ($aiSummary)
        <div style="background:#FAF8FF;border:1px solid #E5DEFF;padding:14px 16px;border-radius:12px;font-size:14px;">
            {{ $aiSummary }}
        </div>
    @else
        <div class="muted">Klik tombol <strong>Buat Ringkasan AI</strong> untuk menghasilkan laporan eksekutif otomatis.</div>
    @endif
</div>

<div class="grid grid-4" style="margin-bottom: 20px;">
    @foreach (['RIDE_MOTOR' => 'FlexRide Motor', 'RIDE_MOBIL' => 'FlexRide Mobil', 'FLEX_FOOD' => 'FlexFood Kuliner', 'FLEX_SEND' => 'FlexSend Belanja'] as $code => $label)
        @php $row = $serviceBreakdown->get($code); @endphp
        <div class="card">
            <span class="badge badge-purple">{{ $code }}</span>
            <div style="font-weight:700;margin-top:8px;">{{ $label }}</div>
            <div style="font-size:20px;font-weight:800;margin:4px 0;">{{ $row ? number_format($row->total) : 0 }} pesanan</div>
            <div class="muted">Nilai Transaksi: Rp {{ number_format($row->volume ?? 0, 0, ',', '.') }}</div>
        </div>
    @endforeach
</div>

<div class="grid grid-2">
    <div class="card">
        <div class="card-header">
            <h2 class="card-title">Pesanan Terbaru</h2>
            <a href="{{ route('admin.orders') }}" class="btn btn-outline btn-sm">Lihat Semua</a>
        </div>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Kode</th>
                    <th>Layanan</th>
                    <th>Pelanggan</th>
                    <th>Total</th>
                    <th>Status</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($recentOrders as $o)
                    <tr>
                        <td><strong>{{ $o->order_code }}</strong></td>
                        <td><span class="badge badge-purple">{{ $o->service_type }}</span></td>
                        <td>{{ $o->customer->name ?? '-' }}</td>
                        <td>Rp {{ number_format($o->total_customer_pay, 0, ',', '.') }}</td>
                        <td>
                            <span class="badge {{ $o->status === 'COMPLETED' ? 'badge-success' : ($o->status === 'CANCELLED' ? 'badge-danger' : 'badge-info') }}">
                                {{ $o->status }}
                            </span>
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="5" class="muted">Belum ada data pesanan.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>

    <div class="card">
        <div class="card-header">
            <h2 class="card-title">Pendaftaran Menunggu Verifikasi</h2>
            <a href="{{ route('admin.registrations', ['status' => 'PENDING']) }}" class="btn btn-outline btn-sm">Kelola</a>
        </div>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Pemohon</th>
                    <th>Peran</th>
                    <th>Waktu</th>
                    <th>Aksi Cepat</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($pendingRegistrations as $reg)
                    <tr>
                        <td>
                            <strong>{{ $reg->user->name ?? 'Pemohon' }}</strong><br>
                            <span class="muted">{{ $reg->user->phone ?? $reg->user->email ?? '-' }}</span>
                        </td>
                        <td><span class="badge badge-warn">{{ $reg->applicant_role }}</span></td>
                        <td class="muted">{{ optional($reg->created_at)->format('d M H:i') }}</td>
                        <td>
                            <form class="inline-form" method="POST" action="{{ route('admin.registrations.decide', $reg->id) }}">
                                @csrf
                                <input type="hidden" name="action" value="approve">
                                <button type="submit" class="btn btn-success btn-sm">Setujui</button>
                            </form>
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="4" class="muted">Tidak ada antrian pendaftaran baru.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
</div>
@endsection
