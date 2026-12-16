@extends('layouts.admin')

@section('title', 'Data Pelanggan')
@section('page_title', 'Direktori Pelanggan (Customer App)')
@section('page_subtitle', 'Daftar pengguna Customer App yang terhubung melalui registrasi Email, WhatsApp OTP, dan Google Sign-In')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.customers') }}" style="display:flex;gap:12px;">
        <input type="text" name="q" class="input" value="{{ $searchQuery }}" placeholder="Cari nama pelanggan, email, atau nomor WhatsApp...">
        <button type="submit" class="btn btn-primary">Cari</button>
    </form>
</div>

<div class="card">
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Nama Pelanggan</th>
                <th>Email</th>
                <th>No. WhatsApp</th>
                <th>Push FCM</th>
                <th>Total Pesanan</th>
                <th>Status</th>
                <th>Terdaftar</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($customers as $c)
                <tr>
                    <td><strong>{{ $c->name }}</strong></td>
                    <td>{{ $c->email ?? '-' }}</td>
                    <td>{{ $c->phone ?? '-' }}</td>
                    <td>
                        <span class="badge {{ !empty($c->fcm_token) ? 'badge-success' : 'badge-warn' }}">
                            {{ !empty($c->fcm_token) ? 'FCM Aktif' : 'Belum Sync' }}
                        </span>
                    </td>
                    <td><strong>{{ $orderCounts[$c->id] ?? 0 }}</strong> pesanan</td>
                    <td><span class="badge badge-success">{{ $c->status }}</span></td>
                    <td class="muted">{{ optional($c->created_at)->format('d M Y H:i') }}</td>
                </tr>
            @empty
                <tr><td colspan="7" class="muted">Belum ada pelanggan terdaftar.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
    <div style="margin-top:16px;">{{ $customers->links() }}</div>
</div>
@endsection
