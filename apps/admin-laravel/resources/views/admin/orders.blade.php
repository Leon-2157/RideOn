@extends('layouts.admin')

@section('title', 'Data Pesanan')
@section('page_title', 'Basis Data Pesanan (FlexRide, FlexFood, FlexSend)')
@section('page_subtitle', 'Pemantauan transaksi pesanan, pembagian komisi 5%:5%, dan bukti belanja FlexSend')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.orders') }}" class="form-row" style="margin-bottom:0;align-items:end;">
        <div>
            <label class="form-label">Cari Kode / Alamat</label>
            <input type="text" name="q" class="input" value="{{ $searchQuery }}" placeholder="Contoh: ORD-...">
        </div>
        <div>
            <label class="form-label">Layanan</label>
            <select name="service">
                <option value="ALL" {{ $currentService === 'ALL' ? 'selected' : '' }}>Semua Layanan</option>
                @foreach (['RIDE_MOTOR', 'RIDE_MOBIL', 'FLEX_FOOD', 'FLEX_SEND'] as $st)
                    <option value="{{ $st }}" {{ $currentService === $st ? 'selected' : '' }}>{{ $st }}</option>
                @endforeach
            </select>
        </div>
        <div>
            <label class="form-label">Status</label>
            <select name="status">
                <option value="ALL" {{ $currentStatus === 'ALL' ? 'selected' : '' }}>Semua Status</option>
                @foreach (['CREATED', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING', 'SEARCHING_DRIVER', 'DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT', 'DELIVERED', 'COMPLETED', 'CANCELLED'] as $os)
                    <option value="{{ $os }}" {{ $currentStatus === $os ? 'selected' : '' }}>{{ $os }}</option>
                @endforeach
            </select>
        </div>
        <div>
            <button type="submit" class="btn btn-primary">Filter Data</button>
        </div>
    </form>
</div>

<div class="card">
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Kode &amp; Waktu</th>
                <th>Layanan</th>
                <th>Pihak Terkait</th>
                <th>Rute &amp; Item</th>
                <th>Tagihan &amp; Komisi</th>
                <th>Pembayaran</th>
                <th>Status</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($orders as $o)
                <tr>
                    <td>
                        <strong>{{ $o->order_code }}</strong><br>
                        <span class="muted">{{ optional($o->created_at)->format('d M Y H:i') }}</span>
                    </td>
                    <td>
                        <span class="badge badge-purple">{{ $o->service_type }}</span><br>
                        <span class="muted">{{ $o->vehicle_type }} · {{ number_format((float) $o->distance_km, 1) }} km</span>
                    </td>
                    <td style="font-size:12.5px;">
                        <div>Cust: <strong>{{ $o->customer->name ?? '-' }}</strong></div>
                        @if ($o->store)
                            <div>Toko: <strong>{{ $o->store->store_name }}</strong></div>
                        @endif
                        @if ($o->driver && $o->driver->user)
                            <div>Driver: <strong>{{ $o->driver->user->name }}</strong> ({{ $o->driver->vehicle_plate }})</div>
                        @endif
                    </td>
                    <td style="font-size:12.5px;max-width:280px;">
                        <div><strong>Jemput:</strong> {{ \Illuminate\Support\Str::limit($o->pickup_address, 55) }}</div>
                        <div><strong>Tujuan:</strong> {{ \Illuminate\Support\Str::limit($o->dropoff_address, 55) }}</div>
                        @if ($o->items->isNotEmpty())
                            <div class="muted" style="margin-top:3px;">
                                Item: {{ $o->items->map(fn ($i) => $i->qty . 'x ' . $i->item_name)->implode(', ') }}
                            </div>
                        @endif
                        @if ($o->receipt_photo_url)
                            <a href="{{ $backend->resolveMediaUrl($o->receipt_photo_url) }}" target="_blank" style="color:var(--primary);font-weight:600;">[Foto Nota]</a>
                        @endif
                    </td>
                    <td style="font-size:12.5px;">
                        <div>Total: <strong>Rp {{ number_format($o->total_customer_pay, 0, ',', '.') }}</strong></div>
                        <div class="muted">Ongkir: Rp {{ number_format($o->delivery_fee, 0, ',', '.') }}</div>
                        <div class="muted">Komisi: Rp {{ number_format($o->platform_commission_driver + $o->platform_commission_store, 0, ',', '.') }}</div>
                    </td>
                    <td>
                        <span class="badge {{ $o->payment_method === 'QRIS' ? 'badge-purple' : 'badge-info' }}">{{ $o->payment_method }}</span><br>
                        <span class="badge {{ $o->payment_status === 'PAID' ? 'badge-success' : 'badge-warn' }}" style="margin-top:4px;">{{ $o->payment_status }}</span>
                    </td>
                    <td>
                        <span class="badge {{ $o->status === 'COMPLETED' ? 'badge-success' : ($o->status === 'CANCELLED' ? 'badge-danger' : 'badge-info') }}">
                            {{ $o->status }}
                        </span>
                    </td>
                </tr>
            @empty
                <tr><td colspan="7" class="muted">Belum ada data pesanan yang sesuai filter.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
    <div style="margin-top:16px;">{{ $orders->links() }}</div>
</div>
@endsection
