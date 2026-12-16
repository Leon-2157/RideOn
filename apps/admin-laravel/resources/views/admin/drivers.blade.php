@extends('layouts.admin')

@section('title', 'Mitra Driver')
@section('page_title', 'Direktori Mitra Driver')
@section('page_subtitle', 'Daftar pengemudi Motor & Mobil, saldo dompet (toleransi minus Rp 20.000), dan limit modal kas talangan')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.drivers') }}" style="display:flex;gap:12px;">
        <input type="text" name="q" class="input" value="{{ $searchQuery }}" placeholder="Cari nama driver, nomor WA, merek, atau plat kendaraan...">
        <button type="submit" class="btn btn-primary">Cari</button>
    </form>
</div>

<div class="card">
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Nama &amp; Kontak</th>
                <th>Kendaraan</th>
                <th>Status Online</th>
                <th>Saldo Dompet</th>
                <th>Modal Kas FlexSend</th>
                <th>Performa</th>
                <th>Aksi</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($drivers as $d)
                @php $bal = (int) ($wallets[$d->id] ?? 0); @endphp
                <tr>
                    <td>
                        <strong>{{ $d->user->name ?? '-' }}</strong><br>
                        <span class="muted">{{ $d->user->phone ?? '-' }} · {{ $d->user->email ?? '-' }}</span>
                    </td>
                    <td>
                        <span class="badge badge-info">{{ $d->vehicle_type }}</span>
                        <strong>{{ $d->vehicle_plate }}</strong><br>
                        <span class="muted">{{ $d->vehicle_brand }}</span>
                    </td>
                    <td>
                        <span class="badge {{ $d->is_online ? 'badge-success' : 'badge-warn' }}">
                            {{ $d->is_online ? 'ONLINE' : 'OFFLINE' }}
                        </span>
                        <span class="badge {{ ($d->user->status ?? '') === 'ACTIVE' ? 'badge-success' : 'badge-danger' }}">
                            {{ $d->user->status ?? '-' }}
                        </span>
                    </td>
                    <td>
                        <strong style="color: {{ $bal < 0 ? 'var(--danger)' : 'var(--ink)' }};">
                            Rp {{ number_format($bal, 0, ',', '.') }}
                        </strong>
                    </td>
                    <td>Rp {{ number_format($d->cash_float_amount, 0, ',', '.') }}</td>
                    <td>⭐ {{ number_format((float) $d->rating_avg, 2) }} ({{ $d->total_trips }} trip)</td>
                    <td>
                        <form method="POST" action="{{ route('admin.drivers.toggle', $d->id) }}">
                            @csrf
                            <button type="submit" class="btn btn-outline btn-sm">
                                {{ ($d->user->status ?? '') === 'SUSPENDED' ? 'Aktifkan' : 'Suspend' }}
                            </button>
                        </form>
                    </td>
                </tr>
            @empty
                <tr><td colspan="7" class="muted">Belum ada mitra driver terdaftar.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
    <div style="margin-top:16px;">{{ $drivers->links() }}</div>
</div>
@endsection
