@extends('layouts.admin')

@section('title', 'Laporan Periodik')
@section('page_title', 'Rekapitulasi Laporan Periodik & Kinerja Driver')
@section('page_subtitle', 'Filter laporan harian, bulanan, atau rentang tanggal khusus lengkap dengan rekap per driver dan ekspor CSV')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.reports') }}" class="form-row" style="align-items:end;margin-bottom:0;">
        <div>
            <label class="form-label">Mode Periode</label>
            <select name="period">
                <option value="monthly" {{ $period === 'monthly' ? 'selected' : '' }}>Bulanan</option>
                <option value="daily" {{ $period === 'daily' ? 'selected' : '' }}>Harian</option>
                <option value="custom" {{ $period === 'custom' ? 'selected' : '' }}>Rentang Tanggal</option>
            </select>
        </div>
        <div>
            <label class="form-label">Bulan (Mode Bulanan)</label>
            <input type="month" name="month" class="input" value="{{ $month }}">
        </div>
        <div>
            <label class="form-label">Dari Tanggal</label>
            <input type="date" name="start_date" class="input" value="{{ $startDate }}">
        </div>
        <div>
            <label class="form-label">Sampai Tanggal</label>
            <input type="date" name="end_date" class="input" value="{{ $endDate }}">
        </div>
        <div>
            <label class="form-label">Layanan</label>
            <select name="service">
                <option value="ALL" {{ $currentService === 'ALL' ? 'selected' : '' }}>Semua Layanan</option>
                @foreach (['RIDE_MOTOR', 'RIDE_MOBIL', 'FLEX_FOOD', 'FLEX_SEND'] as $svc)
                    <option value="{{ $svc }}" {{ $currentService === $svc ? 'selected' : '' }}>{{ $svc }}</option>
                @endforeach
            </select>
        </div>
        <div style="display:flex;gap:8px;">
            <button type="submit" class="btn btn-primary">Tampilkan</button>
            <a href="{{ route('admin.reports.export', request()->query()) }}" class="btn btn-outline">Unduh CSV</a>
        </div>
    </form>
</div>

<div class="grid grid-4" style="margin-bottom: 18px;">
    <div class="card">
        <div class="kpi-label">Order Periode ({{ $startDate }} s.d. {{ $endDate }})</div>
        <div class="kpi-value">{{ number_format($summary['completed_orders']) }}</div>
        <div class="kpi-sub">Total masuk: {{ $summary['total_orders'] }} · Batal: {{ $summary['cancelled_orders'] }}</div>
    </div>
    <div class="card">
        <div class="kpi-label">Total Ongkir Selesai</div>
        <div class="kpi-value">Rp {{ number_format($summary['total_delivery_fee'], 0, ',', '.') }}</div>
        <div class="kpi-sub">Total GMV: Rp {{ number_format($summary['total_gmv'], 0, ',', '.') }}</div>
    </div>
    <div class="card">
        <div class="kpi-label">Total Dana Talangan</div>
        <div class="kpi-value">Rp {{ number_format($summary['total_talangan'], 0, ',', '.') }}</div>
        <div class="kpi-sub">Akumulasi belanja talangan FlexSend</div>
    </div>
    <div class="card">
        <div class="kpi-label">Pendapatan Komisi / Fee Admin</div>
        <div class="kpi-value" style="color:var(--primary);">Rp {{ number_format($summary['total_platform_revenue'], 0, ',', '.') }}</div>
        <div class="kpi-sub">Driver: Rp {{ number_format($summary['total_driver_commission'], 0, ',', '.') }} · Toko: Rp {{ number_format($summary['total_store_commission'], 0, ',', '.') }}</div>
    </div>
</div>

<div class="card" style="margin-bottom: 18px;">
    <div class="card-header">
        <h2 class="card-title">Rekapitulasi per Mitra Driver</h2>
        <span class="muted">Menggabungkan order selesai, ongkir, talangan, potongan fee, dan kehadiran</span>
    </div>
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Mitra Driver</th>
                <th>Plat</th>
                <th>Order Selesai</th>
                <th>Total Ongkir</th>
                <th>Total Talangan</th>
                <th>Potongan Fee</th>
                <th>Hadir / Jam Aktif</th>
                <th>Saldo Dompet</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($driverRows as $row)
                <tr>
                    <td>
                        <strong>{{ $row['name'] }}</strong><br>
                        <span class="muted">{{ $row['phone'] }} · ⭐ {{ number_format($row['rating_avg'], 2) }}</span>
                    </td>
                    <td><span class="badge badge-info">{{ $row['vehicle_type'] }}</span> {{ $row['plate'] }}</td>
                    <td><strong>{{ $row['completed_orders'] }}</strong></td>
                    <td>Rp {{ number_format($row['total_delivery_fee'], 0, ',', '.') }}</td>
                    <td>Rp {{ number_format($row['total_talangan'], 0, ',', '.') }}</td>
                    <td><strong>Rp {{ number_format($row['total_commission'], 0, ',', '.') }}</strong></td>
                    <td>{{ $row['attendance_days'] }} hari ({{ $row['active_hours'] }} jam)</td>
                    <td style="color: {{ $row['wallet_balance'] < 0 ? 'var(--danger)' : 'var(--ink)' }};">
                        <strong>Rp {{ number_format($row['wallet_balance'], 0, ',', '.') }}</strong>
                    </td>
                </tr>
            @empty
                <tr><td colspan="8" class="muted">Belum ada data rekap driver pada periode ini.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
</div>

<div class="card">
    <h2 class="card-title" style="margin-bottom: 12px;">Tren Harian dalam Periode</h2>
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Tanggal</th>
                <th>Order Selesai</th>
                <th>Total Ongkir</th>
                <th>Pendapatan Komisi / Fee</th>
                <th>Total GMV</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($dailyTrend as $day)
                <tr>
                    <td><strong>{{ $day['date'] }}</strong></td>
                    <td>{{ $day['orders'] }}</td>
                    <td>Rp {{ number_format($day['delivery_fee'], 0, ',', '.') }}</td>
                    <td><strong>Rp {{ number_format($day['commission'], 0, ',', '.') }}</strong></td>
                    <td>Rp {{ number_format($day['gmv'], 0, ',', '.') }}</td>
                </tr>
            @empty
                <tr><td colspan="5" class="muted">Belum ada transaksi selesai pada periode ini.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
</div>
@endsection
