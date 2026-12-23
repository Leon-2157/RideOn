@extends('layouts.admin')

@section('title', 'Dashboard Owner')
@section('page_title', 'Dashboard Eksekutif Owner — MARBUN Delivery / RideOn')
@section('page_subtitle', 'Kontrol eksekutif khusus Owner: evaluasi keuangan bulanan, kedisiplinan mitra, penyesuaian saldo, dan audit trail')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('owner.dashboard') }}" style="display:flex;gap:12px;align-items:end;flex-wrap:wrap;">
        <div style="min-width:200px;">
            <label class="form-label">Periode Evaluasi Bulanan</label>
            <input type="month" name="month" class="input" value="{{ $month }}">
        </div>
        <button type="submit" class="btn btn-primary">Lihat Evaluasi</button>
        <a href="{{ route('admin.reports', ['period' => 'monthly', 'month' => $month]) }}" class="btn btn-outline">Buka Laporan Lengkap</a>
        <a href="{{ route('admin.audit_logs') }}" class="btn btn-outline">Lihat Semua Audit Log</a>
    </form>
</div>

<div class="grid grid-4" style="margin-bottom: 18px;">
    <div class="card">
        <div class="kpi-label">Pendapatan Bersih Fee / Komisi ({{ $month }})</div>
        <div class="kpi-value" style="color:var(--primary);">Rp {{ number_format($summary['total_platform_revenue'], 0, ',', '.') }}</div>
        <div class="kpi-sub">Driver: Rp {{ number_format($summary['total_driver_commission'], 0, ',', '.') }} · Toko: Rp {{ number_format($summary['total_store_commission'], 0, ',', '.') }}</div>
    </div>
    <div class="card">
        <div class="kpi-label">Total Omzet Ongkir</div>
        <div class="kpi-value">Rp {{ number_format($summary['total_delivery_fee'], 0, ',', '.') }}</div>
        <div class="kpi-sub">Total GMV: Rp {{ number_format($summary['total_gmv'], 0, ',', '.') }}</div>
    </div>
    <div class="card">
        <div class="kpi-label">Order Selesai</div>
        <div class="kpi-value">{{ number_format($summary['completed_orders']) }}</div>
        <div class="kpi-sub">Masuk: {{ $summary['total_orders'] }} · Batal: {{ $summary['cancelled_orders'] }}</div>
    </div>
    <div class="card">
        <div class="kpi-label">Tiket Komplain Terbuka</div>
        <div class="kpi-value">{{ $openTicketsByCategory->sum() }}</div>
        <div class="kpi-sub">
            @forelse ($openTicketsByCategory as $cat => $cnt)
                {{ $cat }}: {{ $cnt }} ·
            @empty
                Tidak ada komplain terbuka
            @endforelse
        </div>
    </div>
</div>

<div class="grid grid-2" style="margin-bottom: 18px;">
    <div class="card">
        <h2 class="card-title" style="margin-bottom: 12px;">Penyesuaian Saldo Dompet Manual (Eksklusif Owner)</h2>
        <p class="muted" style="margin-top:0;">Sesuai tata kelola Form 11 &amp; 13, koreksi saldo manual hanya dapat dilakukan oleh Owner dan otomatis mencatat <code>actor_user_id</code>, <code>approved_by</code>, serta <code>audit_logs</code>.</p>
        <form method="POST" action="{{ route('owner.wallets.adjust') }}">
            @csrf
            <div class="form-row">
                <div>
                    <label class="form-label">Pilih Mitra Driver</label>
                    <select name="driver_id" required>
                        @foreach ($drivers as $d)
                            @php $bal = (int) ($driverWallets[$d->id]->balance ?? 0); @endphp
                            <option value="{{ $d->id }}">
                                {{ $d->user->name ?? '-' }} ({{ $d->vehicle_plate }}) — Saldo Rp {{ number_format($bal, 0, ',', '.') }}
                            </option>
                        @endforeach
                    </select>
                </div>
                <div>
                    <label class="form-label">Nominal Koreksi (Rp, negatif untuk potong)</label>
                    <input type="number" name="amount" class="input" placeholder="Mis: 15000 atau -5000" required>
                </div>
            </div>
            <div style="margin-bottom: 12px;">
                <label class="form-label">Alasan Koreksi (Wajib Audit)</label>
                <input type="text" name="reason" class="input" placeholder="Mis: Rekonsiliasi selisih setoran tunai / kompensasi order batal" required>
            </div>
            <button type="submit" class="btn btn-primary">Eksekusi Koreksi Saldo</button>
        </form>
    </div>

    <div class="card">
        <h2 class="card-title" style="margin-bottom: 12px;">Evaluasi Performa &amp; Kedisiplinan Driver ({{ $month }})</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Driver</th>
                    <th>Order</th>
                    <th>Hadir / Telat</th>
                    <th>Jam Aktif</th>
                    <th>Fee</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($driverRows as $row)
                    <tr>
                        <td><strong>{{ $row['name'] }}</strong><br><span class="muted">⭐ {{ number_format($row['rating_avg'], 2) }}</span></td>
                        <td><strong>{{ $row['completed_orders'] }}</strong></td>
                        <td>{{ $row['attendance_days'] }} / <span style="color:var(--warn);">{{ $row['late_days'] }}</span></td>
                        <td>{{ $row['active_hours'] }} jam</td>
                        <td>Rp {{ number_format($row['total_commission'], 0, ',', '.') }}</td>
                    </tr>
                @empty
                    <tr><td colspan="5" class="muted">Belum ada data evaluasi driver.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
</div>

<div class="card">
    <div class="card-header">
        <h2 class="card-title">Audit Trail Terbaru (15 Aktivitas Terakhir)</h2>
        <a href="{{ route('admin.audit_logs') }}" class="btn btn-outline btn-sm">Lihat Semua</a>
    </div>
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Waktu</th>
                <th>Pelaku</th>
                <th>Aksi</th>
                <th>Entitas</th>
                <th>Alasan</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($recentAudits as $a)
                <tr>
                    <td style="white-space:nowrap;">{{ $a->created_at?->format('Y-m-d H:i') ?? '-' }}</td>
                    <td><strong>{{ $a->actor_name }}</strong> <span class="badge badge-info">{{ $a->actor_role }}</span></td>
                    <td><span class="badge badge-warn">{{ $a->action }}</span></td>
                    <td>{{ $a->entity_type }}</td>
                    <td>{{ $a->reason ?? '-' }}</td>
                </tr>
            @empty
                <tr><td colspan="5" class="muted">Belum ada aktivitas audit.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
</div>
@endsection
