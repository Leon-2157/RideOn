@extends('layouts.admin')

@section('title', 'Keuangan, QRIS & Klaim')
@section('page_title', 'Keuangan, QRIS Dinamis, Withdraw & Klaim Talangan')
@section('page_subtitle', 'Rekonsiliasi pembayaran otomatis MacroDroid QRIS, pencairan saldo mitra, dan audit komisi 5%:5%')

@section('content')
<div class="tabs">
    <a href="{{ route('admin.finance', ['tab' => 'qris']) }}" class="tab-pill {{ $activeTab === 'qris' ? 'active' : '' }}">Transaksi QRIS ({{ $qrisTransactions->count() }})</a>
    <a href="{{ route('admin.finance', ['tab' => 'mutasi']) }}" class="tab-pill {{ $activeTab === 'mutasi' ? 'active' : '' }}">Mutasi Webhook ({{ $mutasis->count() }})</a>
    <a href="{{ route('admin.finance', ['tab' => 'withdrawals']) }}" class="tab-pill {{ $activeTab === 'withdrawals' ? 'active' : '' }}">Penarikan Saldo ({{ $withdrawals->count() }})</a>
    <a href="{{ route('admin.finance', ['tab' => 'talangan']) }}" class="tab-pill {{ $activeTab === 'talangan' ? 'active' : '' }}">Klaim Talangan Donasi ({{ $talanganClaims->count() }})</a>
    <a href="{{ route('admin.finance', ['tab' => 'ledger']) }}" class="tab-pill {{ $activeTab === 'ledger' ? 'active' : '' }}">Buku Besar Dompet</a>
</div>

@if ($activeTab === 'qris')
    <div class="card" style="margin-bottom: 18px;">
        <h2 class="card-title" style="margin-bottom:10px;">Konfigurasi String Static QRIS Merchant (PayG EMVCo)</h2>
        @if (empty($staticQris))
            <div style="margin-bottom:12px;padding:10px 12px;border-radius:8px;background:#fef3c7;color:#92400e;font-size:13px;">
                <strong>Peringatan:</strong> <code>payg_static_qris</code> masih kosong. PayG saat ini memakai fallback dev <strong>"Rental kursi"</strong> sehingga uang dan notifikasi bank tidak masuk ke rekening tim.
            </div>
        @else
            <div style="margin-bottom:12px;">
                <span class="badge badge-success">Merchant Aktif: {{ $staticQrisMerchant !== '' ? $staticQrisMerchant : 'Terpasang' }}</span>
            </div>
        @endif
        <form method="POST" action="{{ route('admin.finance.qris.setting') }}">
            @csrf
            <div style="display:flex;gap:12px;flex-wrap:wrap;align-items:center;">
                <input type="text" name="payg_static_qris" class="input" style="flex:2;min-width:260px;" value="{{ $staticQris }}" placeholder="00020101021126...6304XXXX">
                <input type="text" name="payment_notify_phone" class="input" style="flex:1;min-width:200px;" value="{{ $paymentNotifyPhone ?? '' }}" placeholder="No. WA Notif Pembayaran (628...)">
                <button type="submit" class="btn btn-primary">Simpan Konfigurasi</button>
            </div>
        </form>
    </div>

    <div class="card">
        <h2 class="card-title" style="margin-bottom:12px;">Daftar Transaksi QRIS Dinamis</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Referensi</th>
                    <th>Tujuan</th>
                    <th>Pengguna</th>
                    <th>Nominal Dasar</th>
                    <th>Kode Unik</th>
                    <th>Total Tagihan</th>
                    <th>Status</th>
                    <th>Aksi</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($qrisTransactions as $qt)
                    <tr>
                        <td><strong>{{ $qt->reference_id }}</strong></td>
                        <td><span class="badge badge-purple">{{ $qt->purpose }}</span></td>
                        <td>{{ $qt->user->name ?? $qt->user_id }}</td>
                        <td>Rp {{ number_format($qt->base_amount ?? $qt->amount, 0, ',', '.') }}</td>
                        <td><strong>+{{ $qt->unique_code ?? 0 }}</strong></td>
                        <td><strong>Rp {{ number_format($qt->amount, 0, ',', '.') }}</strong></td>
                        <td>
                            <span class="badge {{ $qt->status === 'PAID' ? 'badge-success' : 'badge-warn' }}">{{ $qt->status }}</span>
                        </td>
                        <td>
                            @if ($qt->status === 'PENDING')
                                <form method="POST" action="{{ route('admin.finance.qris.confirm', $qt->reference_id) }}">
                                    @csrf
                                    <button type="submit" class="btn btn-success btn-sm">Konfirmasi Lunas</button>
                                </form>
                            @else
                                <span class="muted">{{ $qt->paid_at ?? 'Selesai' }}</span>
                            @endif
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="8" class="muted">Belum ada transaksi QRIS.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
@elseif ($activeTab === 'mutasi')
    <div class="card" style="margin-bottom: 18px;">
        <h2 class="card-title" style="margin-bottom:8px;">Endpoint Webhook Auto-Detect Mutasi (MacroDroid)</h2>
        <p class="muted">Kirim POST ke <code>{{ url('/api/webhook/mutasi') }}</code> dengan header <code>X-Webhook-Secret: &lt;MUTASI_WEBHOOK_SECRET&gt;</code> untuk verifikasi otomatis semua pembayaran QRIS (Order &amp; Top-Up Driver). Pantau notifikasi dari paket <code>id.dana</code> (DANA / DANA Bisnis) dan <code>co.id.bankbsi.superapp</code> (BYOND by BSI).</p>
    </div>

    <div class="card">
        <h2 class="card-title" style="margin-bottom:12px;">Log Mutasi Notifikasi Masuk</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>ID</th>
                    <th>Waktu</th>
                    <th>App</th>
                    <th>Tipe</th>
                    <th>Nominal</th>
                    <th>Pengirim / Isi Notifikasi</th>
                    <th>Status</th>
                    <th>Catatan / Manual Match</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($mutasis as $m)
                    <tr>
                        <td>#{{ $m->id }}</td>
                        <td class="muted">{{ optional($m->created_at)->format('d/m H:i') }}</td>
                        <td><span class="badge badge-purple">{{ $m->app_name }}</span></td>
                        <td><span class="badge {{ $m->tipe === 'CR' ? 'badge-success' : 'badge-warn' }}">{{ $m->tipe }}</span></td>
                        <td><strong>Rp {{ number_format((float) $m->nominal, 0, ',', '.') }}</strong></td>
                        <td>
                            @if ($m->sender)<div><strong>{{ $m->sender }}</strong></div>@endif
                            <div class="muted" style="max-width:300px;white-space:normal;">{{ $m->content }}</div>
                        </td>
                        <td>
                            <span class="badge {{ $m->status === 'MATCHED' ? 'badge-success' : ($m->status === 'UNMATCHED' ? 'badge-warn' : '') }}">{{ $m->status }}</span>
                        </td>
                        <td>
                            <div class="muted" style="margin-bottom:4px;">{{ $m->catatan }}</div>
                            @if ($m->status === 'UNMATCHED' && $pendingQris->isNotEmpty())
                                <form method="POST" action="{{ route('admin.finance.mutasi.match', $m->id) }}" style="display:flex;gap:6px;align-items:center;">
                                    @csrf
                                    <select name="reference_id" class="input" style="padding:4px 6px;font-size:12px;max-width:190px;">
                                        @foreach ($pendingQris as $pq)
                                            <option value="{{ $pq->reference_id }}">{{ $pq->reference_id }} (Rp {{ number_format($pq->amount, 0, ',', '.') }})</option>
                                        @endforeach
                                    </select>
                                    <button type="submit" class="btn btn-success btn-sm">Cocokkan</button>
                                </form>
                            @endif
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="8" class="muted">Belum ada mutasi webhook yang masuk.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
@elseif ($activeTab === 'withdrawals')
    <div class="card">
        <h2 class="card-title" style="margin-bottom:12px;">Pengajuan Penarikan Saldo Mitra (Driver &amp; Toko)</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Pemohon</th>
                    <th>Rekening Tujuan</th>
                    <th>Nominal Tarik</th>
                    <th>Biaya Admin</th>
                    <th>Diterima Bersih</th>
                    <th>Status</th>
                    <th>Keputusan</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($withdrawals as $w)
                    <tr>
                        <td>
                            <strong>{{ $w->requester->name ?? '-' }}</strong><br>
                            <span class="muted">{{ $w->wallet->owner_type ?? '' }}</span>
                        </td>
                        <td>
                            <strong>{{ $w->bank_name }}</strong> · {{ $w->bank_account_number }}<br>
                            <span class="muted">a.n. {{ $w->bank_account_holder }}</span>
                        </td>
                        <td>Rp {{ number_format($w->amount, 0, ',', '.') }}</td>
                        <td>Rp {{ number_format($w->admin_fee, 0, ',', '.') }}</td>
                        <td><strong>Rp {{ number_format($w->net_amount, 0, ',', '.') }}</strong></td>
                        <td>
                            <span class="badge {{ $w->status === 'APPROVED' ? 'badge-success' : ($w->status === 'REJECTED' ? 'badge-danger' : 'badge-warn') }}">
                                {{ $w->status }}
                            </span>
                        </td>
                        <td>
                            @if ($w->status === 'PENDING')
                                <form class="inline-form" method="POST" action="{{ route('admin.finance.withdrawals.decide', $w->id) }}">
                                    @csrf
                                    <input type="hidden" name="action" value="approve">
                                    <button type="submit" class="btn btn-success btn-sm">Setujui Transfer</button>
                                </form>
                                <form class="inline-form" method="POST" action="{{ route('admin.finance.withdrawals.decide', $w->id) }}">
                                    @csrf
                                    <input type="hidden" name="action" value="reject">
                                    <input type="hidden" name="admin_notes" value="Data rekening belum sesuai, saldo dikembalikan.">
                                    <button type="submit" class="btn btn-danger btn-sm">Tolak &amp; Refund</button>
                                </form>
                            @else
                                <span class="muted">{{ $w->admin_notes ?? 'Diproses' }}</span>
                            @endif
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="7" class="muted">Belum ada pengajuan penarikan saldo.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
@elseif ($activeTab === 'talangan')
    <div class="card">
        <h2 class="card-title" style="margin-bottom:12px;">Klaim Talangan Belanja Batal (2-Langkah Donasi Panti Asuhan)</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Order &amp; Driver</th>
                    <th>Nominal Klaim</th>
                    <th>Bukti Foto</th>
                    <th>Panti Asuhan</th>
                    <th>Status</th>
                    <th>Aksi Verifikasi</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($talanganClaims as $tc)
                    <tr>
                        <td>
                            <strong>{{ $tc->order->order_code ?? $tc->order_id }}</strong><br>
                            <span class="muted">{{ $tc->driver->user->name ?? $tc->driver_id }}</span>
                        </td>
                        <td><strong>Rp {{ number_format($tc->claimed_amount, 0, ',', '.') }}</strong></td>
                        <td style="font-size:12.5px;">
                            <a href="{{ $backend->resolveMediaUrl($tc->goods_photo_url) }}" target="_blank" style="color:var(--primary);font-weight:600;">[Barang]</a>
                            <a href="{{ $backend->resolveMediaUrl($tc->receipt_photo_url) }}" target="_blank" style="color:var(--primary);font-weight:600;">[Nota]</a>
                            @if ($tc->donation_photo_url)
                                <a href="{{ $backend->resolveMediaUrl($tc->donation_photo_url) }}" target="_blank" style="color:var(--success);font-weight:600;">[Bukti Donasi]</a>
                            @endif
                        </td>
                        <td>{{ $tc->orphanage_name ?? '-' }}</td>
                        <td><span class="badge badge-info">{{ $tc->status }}</span></td>
                        <td>
                            @if ($tc->status === 'SUBMITTED_STEP1')
                                <form class="inline-form" method="POST" action="{{ route('admin.finance.talangan.decide', $tc->id) }}">
                                    @csrf
                                    <input type="hidden" name="action" value="approve-step1">
                                    <button type="submit" class="btn btn-primary btn-sm">Izinkan Donasi (Step 1)</button>
                                </form>
                                <form class="inline-form" method="POST" action="{{ route('admin.finance.talangan.decide', $tc->id) }}">
                                    @csrf
                                    <input type="hidden" name="action" value="reject">
                                    <button type="submit" class="btn btn-danger btn-sm">Tolak</button>
                                </form>
                            @elseif ($tc->status === 'APPROVED_FOR_DONATION')
                                <form class="inline-form" method="POST" action="{{ route('admin.finance.talangan.decide', $tc->id) }}">
                                    @csrf
                                    <input type="hidden" name="action" value="reimburse">
                                    <button type="submit" class="btn btn-success btn-sm">Cairkan Dana ke Dompet</button>
                                </form>
                            @else
                                <span class="muted">Selesai</span>
                            @endif
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="6" class="muted">Belum ada pengajuan klaim talangan.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
@else
    <div class="card">
        <h2 class="card-title" style="margin-bottom:12px;">Buku Besar Mutasi Dompet (`wallet_transactions`)</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Waktu</th>
                    <th>Tipe Dompet</th>
                    <th>Jenis Mutasi</th>
                    <th>Nominal</th>
                    <th>Saldo Sebelum</th>
                    <th>Saldo Sesudah</th>
                    <th>Keterangan</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($walletTransactions as $wt)
                    <tr>
                        <td class="muted">{{ optional($wt->created_at)->format('d M Y H:i') }}</td>
                        <td><span class="badge badge-purple">{{ $wt->wallet->owner_type ?? '-' }}</span></td>
                        <td><strong>{{ $wt->tx_type }}</strong></td>
                        <td style="color: {{ $wt->amount < 0 ? 'var(--danger)' : 'var(--success)' }};font-weight:700;">
                            {{ $wt->amount >= 0 ? '+' : '' }}Rp {{ number_format($wt->amount, 0, ',', '.') }}
                        </td>
                        <td>Rp {{ number_format($wt->balance_before, 0, ',', '.') }}</td>
                        <td><strong>Rp {{ number_format($wt->balance_after, 0, ',', '.') }}</strong></td>
                        <td>{{ $wt->description }}</td>
                    </tr>
                @empty
                    <tr><td colspan="7" class="muted">Belum ada mutasi buku besar dompet.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>
@endif
@endsection
