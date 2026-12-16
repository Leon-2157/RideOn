@extends('layouts.admin')

@section('title', 'Mitra Toko')
@section('page_title', 'Direktori Mitra Toko & Kuliner')
@section('page_subtitle', 'Daftar warung/restoran FlexFood, jumlah menu aktif, saldo penjualan, dan jam operasional')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.stores') }}" style="display:flex;gap:12px;">
        <input type="text" name="q" class="input" value="{{ $searchQuery }}" placeholder="Cari nama warung, kategori, atau alamat...">
        <button type="submit" class="btn btn-primary">Cari</button>
    </form>
</div>

<div class="card">
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Nama Warung</th>
                <th>Pemilik</th>
                <th>Alamat &amp; Koordinat</th>
                <th>Menu</th>
                <th>Saldo Dompet</th>
                <th>Operasional</th>
                <th>Aksi</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($stores as $st)
                @php $bal = (int) ($wallets[$st->id] ?? 0); @endphp
                <tr>
                    <td>
                        <strong>{{ $st->store_name }}</strong><br>
                        <span class="badge badge-purple">{{ $st->category }}</span>
                        <span class="muted">⭐ {{ number_format((float) $st->rating_avg, 1) }}</span>
                    </td>
                    <td>
                        {{ $st->user->name ?? '-' }}<br>
                        <span class="muted">{{ $st->user->phone ?? '-' }}</span>
                    </td>
                    <td style="max-width:260px;font-size:12.5px;">
                        {{ $st->address }}<br>
                        <span class="muted">{{ $st->lat }}, {{ $st->lng }}</span>
                    </td>
                    <td><strong>{{ $st->menus_count }}</strong> menu</td>
                    <td><strong>Rp {{ number_format($bal, 0, ',', '.') }}</strong></td>
                    <td>
                        <span class="badge {{ $st->is_open ? 'badge-success' : 'badge-danger' }}">
                            {{ $st->is_open ? 'BUKA' : 'TUTUP' }}
                        </span><br>
                        <span class="muted">{{ $st->open_time }} - {{ $st->close_time }}</span>
                    </td>
                    <td>
                        <form method="POST" action="{{ route('admin.stores.toggle', $st->id) }}">
                            @csrf
                            <button type="submit" class="btn btn-outline btn-sm">
                                {{ $st->is_open ? 'Tutup Toko' : 'Buka Toko' }}
                            </button>
                        </form>
                    </td>
                </tr>
            @empty
                <tr><td colspan="7" class="muted">Belum ada mitra toko terdaftar.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
    <div style="margin-top:16px;">{{ $stores->links() }}</div>
</div>
@endsection
