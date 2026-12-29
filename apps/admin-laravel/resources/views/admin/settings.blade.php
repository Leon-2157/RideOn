@extends('layouts.admin')

@section('title', 'Tarif, Promo, AI & CS')
@section('page_title', 'Pengaturan Tarif, Promo, Provider AI, Tiket CS & WhatsApp')
@section('page_subtitle', 'Konfigurasi rumus ongkir, kode diskon, failover LLM AES-256-GCM, balasan Dual-Email CS, dan WA Gateway')

@section('content')
<div class="tabs">
    <a href="{{ route('admin.settings', ['tab' => 'tariffs']) }}" class="tab-pill {{ $activeTab === 'tariffs' ? 'active' : '' }}">Pengaturan Tarif</a>
    <a href="{{ route('admin.settings', ['tab' => 'promos']) }}" class="tab-pill {{ $activeTab === 'promos' ? 'active' : '' }}">Manajemen Promo ({{ $promotions->count() }})</a>
    <a href="{{ route('admin.settings', ['tab' => 'ai']) }}" class="tab-pill {{ $activeTab === 'ai' ? 'active' : '' }}">Provider AI ({{ $aiProviders->count() }})</a>
    <a href="{{ route('admin.settings', ['tab' => 'tickets']) }}" class="tab-pill {{ $activeTab === 'tickets' ? 'active' : '' }}">Tiket Bantuan CS ({{ $supportTickets->count() }})</a>
    <a href="{{ route('admin.settings', ['tab' => 'whatsapp']) }}" class="tab-pill {{ $activeTab === 'whatsapp' ? 'active' : '' }}">WhatsApp Gateway</a>
</div>

@if ($activeTab === 'tariffs')
    <div class="grid grid-2">
        @foreach ($pricingRules as $rule)
            <div class="card">
                <div class="card-header">
                    <h2 class="card-title">{{ $rule->service_type }}</h2>
                    <span class="badge badge-success">Komisi {{ $rule->driver_commission_pct }}% : {{ $rule->store_commission_pct }}%</span>
                </div>
                <form method="POST" action="{{ route('admin.settings.pricing.update', $rule->id) }}">
                    @csrf
                    @method('PUT')
                    <div class="form-row">
                        <div>
                            <label class="form-label">Tarif Dasar (Rp)</label>
                            <input type="number" name="base_fare" class="input" value="{{ $rule->base_fare }}" required>
                        </div>
                        <div>
                            <label class="form-label">Jarak Dasar (Km)</label>
                            <input type="number" step="0.1" name="base_distance_km" class="input" value="{{ $rule->base_distance_km }}" required>
                        </div>
                    </div>
                    <div class="form-row">
                        <div>
                            <label class="form-label">Tarif per Km (Rp)</label>
                            <input type="number" name="per_km_fare" class="input" value="{{ $rule->per_km_fare }}" required>
                        </div>
                        <div>
                            <label class="form-label">Tarif Minimum (Rp)</label>
                            <input type="number" name="min_fare" class="input" value="{{ $rule->min_fare }}" required>
                        </div>
                    </div>
                    <div class="form-row">
                        <div>
                            <label class="form-label">Biaya Singgah Ekstra / Stop (Rp)</label>
                            <input type="number" name="extra_stop_fee" class="input" value="{{ $rule->extra_stop_fee }}" required>
                        </div>
                        <div>
                            <label class="form-label">Biaya Aplikasi Tetap (Rp)</label>
                            <input type="number" name="platform_fee_fixed" class="input" value="{{ $rule->platform_fee_fixed }}" required>
                        </div>
                    </div>
                    <div class="form-row">
                        <div>
                            <label class="form-label">Komisi Driver (%)</label>
                            <input type="number" step="0.1" name="driver_commission_pct" class="input" value="{{ $rule->driver_commission_pct }}" required>
                        </div>
                        <div>
                            <label class="form-label">Komisi Toko (%)</label>
                            <input type="number" step="0.1" name="store_commission_pct" class="input" value="{{ $rule->store_commission_pct }}" required>
                        </div>
                    </div>
                    <button type="submit" class="btn btn-primary">Simpan Tarif {{ $rule->service_type }}</button>
                </form>
            </div>
        @endforeach
    </div>

@elseif ($activeTab === 'promos')
    <div class="card" style="margin-bottom: 18px;">
        <h2 class="card-title" style="margin-bottom: 12px;">Tambah Kode Promo Baru</h2>
        <form method="POST" action="{{ route('admin.settings.promotions.store') }}" enctype="multipart/form-data">
            @csrf
            <div class="form-row">
                <div>
                    <label class="form-label">Kode Promo</label>
                    <input type="text" name="code" class="input" placeholder="HEMATACEH" value="{{ old('code') }}" required>
                </div>
                <div>
                    <label class="form-label">Judul Promo</label>
                    <input type="text" name="title" class="input" placeholder="Diskon Ongkir Mahasiswa" value="{{ old('title') }}" required>
                </div>
                <div>
                    <label class="form-label">Tipe Diskon</label>
                    <select name="discount_type">
                        <option value="FIXED" {{ old('discount_type') === 'FIXED' ? 'selected' : '' }}>Potongan Rupiah (FIXED)</option>
                        <option value="PERCENTAGE" {{ old('discount_type') === 'PERCENTAGE' ? 'selected' : '' }}>Persentase (%)</option>
                    </select>
                </div>
            </div>
            <div class="form-row">
                <div>
                    <label class="form-label">Nilai Diskon</label>
                    <input type="number" name="discount_value" class="input" value="{{ old('discount_value', 5000) }}" required>
                </div>
                <div>
                    <label class="form-label">Min. Belanja (Rp)</label>
                    <input type="number" name="min_order_amount" class="input" value="{{ old('min_order_amount', 15000) }}" required>
                </div>
                <div>
                    <label class="form-label">Kuota</label>
                    <input type="number" name="quota" class="input" value="{{ old('quota', 100) }}" required>
                </div>
            </div>
            <div style="margin-bottom: 12px;">
                <label class="form-label">Deskripsi</label>
                <input type="text" name="description" class="input" placeholder="Keterangan syarat promo..." value="{{ old('description') }}">
            </div>
            <div style="margin-bottom: 14px;">
                <label class="form-label">Banner Promo <span class="muted" style="font-weight:400;">(Opsional — JPG/PNG/WEBP, maks 5 MB, rasio ideal 2.3:1)</span></label>
                <div style="display:flex;align-items:center;gap:12px;flex-wrap:wrap;">
                    <input type="file" name="banner" id="promo-banner-input" class="input" accept=".jpg,.jpeg,.png,.webp,image/jpeg,image/png,image/webp" style="max-width:380px;">
                    <img id="promo-banner-preview" alt="Preview Banner" style="display:none;width:138px;height:60px;object-fit:cover;border-radius:8px;border:1px solid var(--border);">
                </div>
                @error('banner')
                    <div style="color:#DC2626;font-size:12px;margin-top:4px;">{{ $message }}</div>
                @enderror
            </div>
            <button type="submit" class="btn btn-primary">Tambah Promo</button>
        </form>
        <script>
            (function () {
                const input = document.getElementById('promo-banner-input');
                const preview = document.getElementById('promo-banner-preview');
                if (!input || !preview) return;
                input.addEventListener('change', function () {
                    const file = this.files && this.files[0];
                    if (!file) {
                        preview.style.display = 'none';
                        preview.removeAttribute('src');
                        return;
                    }
                    const reader = new FileReader();
                    reader.onload = function (e) {
                        preview.src = e.target.result;
                        preview.style.display = 'block';
                    };
                    reader.readAsDataURL(file);
                });
            })();
        </script>
    </div>

    <div class="card">
        <h2 class="card-title" style="margin-bottom:12px;">Daftar Promo</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Banner</th>
                    <th>Kode</th>
                    <th>Judul</th>
                    <th>Diskon</th>
                    <th>Min. Order</th>
                    <th>Terpakai / Kuota</th>
                    <th>Status</th>
                    <th>Aksi</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($promotions as $p)
                    <tr>
                        <td style="min-width:130px;">
                            @if (!empty($p->banner_preview_url))
                                <a href="{{ $p->banner_preview_url }}" target="_blank" rel="noopener" title="Lihat banner penuh">
                                    <img src="{{ $p->banner_preview_url }}" alt="Banner {{ $p->code }}" style="width:115px;height:50px;object-fit:cover;border-radius:8px;border:1px solid var(--border);display:block;margin-bottom:4px;">
                                </a>
                            @else
                                <div class="muted" style="font-size:11.5px;margin-bottom:4px;">Tanpa banner</div>
                            @endif
                            <form class="inline-form" method="POST" action="{{ route('admin.settings.promotions.banner', $p->id) }}" enctype="multipart/form-data">
                                @csrf
                                <label class="btn btn-outline btn-sm" style="cursor:pointer;padding:2px 8px;font-size:11px;">
                                    {{ !empty($p->banner_preview_url) ? 'Ganti' : 'Upload' }}
                                    <input type="file" name="banner" accept=".jpg,.jpeg,.png,.webp,image/jpeg,image/png,image/webp" style="display:none;" onchange="this.form.submit()">
                                </label>
                            </form>
                            @if (!empty($p->banner_preview_url))
                                <form class="inline-form" method="POST" action="{{ route('admin.settings.promotions.banner', $p->id) }}">
                                    @csrf
                                    <input type="hidden" name="remove_banner" value="1">
                                    <button type="submit" class="btn btn-danger btn-sm" style="padding:2px 6px;font-size:11px;" title="Hapus banner">&times;</button>
                                </form>
                            @endif
                        </td>
                        <td><strong>{{ $p->code }}</strong></td>
                        <td>{{ $p->title }}</td>
                        <td>
                            {{ $p->discount_type === 'PERCENTAGE' ? $p->discount_value . '%' : 'Rp ' . number_format($p->discount_value, 0, ',', '.') }}
                        </td>
                        <td>Rp {{ number_format($p->min_order_amount, 0, ',', '.') }}</td>
                        <td>{{ $p->used_count }} / {{ $p->quota }}</td>
                        <td>
                            <span class="badge {{ $p->is_active ? 'badge-success' : 'badge-danger' }}">
                                {{ $p->is_active ? 'AKTIF' : 'NONAKTIF' }}
                            </span>
                        </td>
                        <td>
                            <form class="inline-form" method="POST" action="{{ route('admin.settings.promotions.toggle', $p->id) }}">
                                @csrf
                                <button type="submit" class="btn btn-outline btn-sm">{{ $p->is_active ? 'Nonaktifkan' : 'Aktifkan' }}</button>
                            </form>
                            <form class="inline-form" method="POST" action="{{ route('admin.settings.promotions.delete', $p->id) }}">
                                @csrf
                                @method('DELETE')
                                <button type="submit" class="btn btn-danger btn-sm">Hapus</button>
                            </form>
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="8" class="muted">Belum ada promo.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>

@elseif ($activeTab === 'ai')
    <div class="grid grid-2" style="margin-bottom: 18px;">
        <div class="card">
            <h2 class="card-title" style="margin-bottom: 12px;">Tambah Provider AI Universal (AES-256-GCM)</h2>
            <form method="POST" action="{{ route('admin.settings.ai.store') }}">
                @csrf
                <div class="form-row">
                    <div>
                        <label class="form-label">Nama Tampilan</label>
                        <input type="text" name="display_name" class="input" placeholder="Gemini 2.5 Flash Primary" required>
                    </div>
                    <div>
                        <label class="form-label">Protokol Adapter</label>
                        <select name="adapter_type">
                            <option value="gemini_native">gemini_native</option>
                            <option value="openai_compatible">openai_compatible</option>
                        </select>
                    </div>
                </div>
                <div class="form-row">
                    <div>
                        <label class="form-label">Base URL</label>
                        <input type="text" name="base_url" class="input" value="https://generativelanguage.googleapis.com/v1beta" required>
                    </div>
                    <div>
                        <label class="form-label">Nama Model</label>
                        <input type="text" name="model_name" class="input" placeholder="gemini-2.5-flash" required>
                    </div>
                </div>
                <div class="form-row">
                    <div>
                        <label class="form-label">API Key (Disimpan Terenkripsi)</label>
                        <input type="password" name="api_key" class="input" placeholder="AIza... atau sk-..." required>
                    </div>
                    <div>
                        <label class="form-label">Urutan Prioritas (1 = Utama)</label>
                        <input type="number" name="priority_order" class="input" value="1" min="1" required>
                    </div>
                </div>
                <button type="submit" class="btn btn-primary">Simpan Provider AI</button>
            </form>
        </div>

        <div class="card">
            <h2 class="card-title" style="margin-bottom: 12px;">Uji Prompt AI Router</h2>
            <form method="POST" action="{{ route('admin.settings.ai.test') }}">
                @csrf
                <label class="form-label">Pesan Uji</label>
                <textarea name="prompt" rows="3" style="margin-bottom:12px;" required>Halo AI RideOn, sebutkan 3 layanan utama RideOn di Lhokseumawe.</textarea>
                <button type="submit" class="btn btn-outline">Kirim Test Prompt</button>
            </form>
            @if ($aiTestOutput)
                <div style="margin-top:12px;padding:12px;background:#FAF8FF;border:1px solid #E5DEFF;border-radius:10px;font-size:13px;">
                    {{ $aiTestOutput }}
                </div>
            @endif
        </div>
    </div>

    <div class="card">
        <h2 class="card-title" style="margin-bottom: 12px;">Daftar Provider AI Terdaftar</h2>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Prioritas</th>
                    <th>Nama Provider</th>
                    <th>Protokol</th>
                    <th>Model</th>
                    <th>API Key (Masked)</th>
                    <th>Status</th>
                    <th>Aksi</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($aiProviders as $ap)
                    <tr>
                        <td><strong>#{{ $ap->priority_order }}</strong></td>
                        <td>{{ $ap->display_name }}</td>
                        <td><span class="badge badge-purple">{{ $ap->adapter_type }}</span></td>
                        <td>{{ $ap->model_name }}</td>
                        <td><code>{{ $ap->masked_key }}</code></td>
                        <td>
                            <span class="badge {{ $ap->is_active ? 'badge-success' : 'badge-danger' }}">
                                {{ $ap->is_active ? 'AKTIF' : 'NONAKTIF' }}
                            </span>
                        </td>
                        <td>
                            <form class="inline-form" method="POST" action="{{ route('admin.settings.ai.toggle', $ap->id) }}">
                                @csrf
                                <button type="submit" class="btn btn-outline btn-sm">{{ $ap->is_active ? 'Matikan' : 'Aktifkan' }}</button>
                            </form>
                            <form class="inline-form" method="POST" action="{{ route('admin.settings.ai.delete', $ap->id) }}">
                                @csrf
                                @method('DELETE')
                                <button type="submit" class="btn btn-danger btn-sm">Hapus</button>
                            </form>
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="7" class="muted">Belum ada provider AI terdaftar.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>

@elseif ($activeTab === 'tickets')
    <div class="card">
        <div class="card-header">
            <h2 class="card-title">Tiket Bantuan CS (Kategori Kendala &amp; Balasan Multi-Kanal)</h2>
            <form method="GET" action="{{ route('admin.settings') }}" style="display:flex;gap:8px;align-items:center;">
                <input type="hidden" name="tab" value="tickets">
                <select name="ticket_category" style="width:auto;">
                    <option value="ALL">Semua Kategori</option>
                    @foreach (['KETERLAMBATAN', 'BARANG_TIDAK_SESUAI', 'SELISIH_BIAYA', 'LAYANAN_KURIR', 'AKUN_APLIKASI', 'LAINNYA'] as $cat)
                        <option value="{{ $cat }}" {{ ($currentTicketCategory ?? 'ALL') === $cat ? 'selected' : '' }}>{{ $cat }}</option>
                    @endforeach
                </select>
                <button type="submit" class="btn btn-outline btn-sm">Filter</button>
            </form>
        </div>
        <div class="table-wrap">
            <table>
                <thead>
                <tr>
                    <th>Kontak, Kanal &amp; Kategori</th>
                    <th>Subjek &amp; Keluhan</th>
                    <th>Status</th>
                    <th>Balas &amp; Selesaikan</th>
                </tr>
                </thead>
                <tbody>
                @forelse ($supportTickets as $t)
                    <tr>
                        <td>
                            <strong>{{ $t->sender_contact }}</strong><br>
                            <span class="badge badge-info">{{ $t->channel }}</span>
                            <span class="badge badge-purple">{{ $t->category ?? 'LAINNYA' }}</span>
                            @if ($t->driver && $t->driver->user)
                                <div class="muted" style="margin-top:4px;">Driver: {{ $t->driver->user->name }}</div>
                            @endif
                        </td>
                        <td style="max-width:340px;">
                            <strong>{{ $t->subject }}</strong>
                            <div style="font-size:12.5px;margin-top:4px;">{{ $t->body }}</div>
                            @if ($t->admin_reply)
                                <div style="margin-top:6px;padding:8px;background:#F0FDF4;border-radius:8px;font-size:12px;">
                                    <strong>Balasan Admin:</strong> {{ $t->admin_reply }}
                                </div>
                            @endif
                        </td>
                        <td>
                            <span class="badge {{ $t->status === 'RESOLVED' ? 'badge-success' : 'badge-warn' }}">{{ $t->status }}</span>
                        </td>
                        <td style="min-width:260px;">
                            <form method="POST" action="{{ route('admin.settings.tickets.reply', $t->id) }}">
                                @csrf
                                <input type="text" name="reply" class="input" placeholder="Tulis balasan resmi CS..." style="margin-bottom:6px;" required>
                                <div style="display:flex;gap:6px;">
                                    <select name="status" style="width:auto;">
                                        <option value="RESOLVED">RESOLVED</option>
                                        <option value="IN_PROGRESS">IN_PROGRESS</option>
                                        <option value="CLOSED">CLOSED</option>
                                    </select>
                                    <button type="submit" class="btn btn-primary btn-sm">Kirim Balasan</button>
                                </div>
                            </form>
                        </td>
                    </tr>
                @empty
                    <tr><td colspan="4" class="muted">Belum ada tiket bantuan CS.</td></tr>
                @endforelse
                </tbody>
            </table>
        </div>
    </div>

@else
    <div class="card">
        <div class="card-header">
            <div>
                <h2 class="card-title">Status Koneksi WhatsApp Multi-Device Gateway (Baileys)</h2>
                <span class="muted">Sesi tersimpan otomatis di tabel MySQL <code>whatsapp_sessions</code> ({{ $waStatus['session_keys'] }} kunci sesi)</span>
            </div>
            <form method="POST" action="{{ route('admin.settings.wa.restart') }}">
                @csrf
                <button type="submit" class="btn btn-outline btn-sm">Restart Sesi WA</button>
            </form>
        </div>

        @if (!empty($waStatus['sandbox']))
            <div style="margin-top:12px;padding:12px 14px;border-radius:10px;border:1px solid #F59E0B;background:#FFFBEB;color:#92400E;font-size:13px;">
                <strong>Mode Sandbox Aktif (<code>GATEWAY_SANDBOX_MODE=true</code>):</strong>
                QR code di bawah hanya mock (<code>sandbox-qr-mock</code>) dan tidak bisa dipindai WhatsApp.
                Ubah <code>GATEWAY_SANDBOX_MODE=false</code> di file <code>.env</code> server lalu recreate/restart container <code>wa-gateway</code> untuk mengaktifkan pairing Baileys sungguhan.
            </div>
        @endif

        <div style="margin-top:12px;">
            Status:
            <span class="badge {{ $waStatus['connected'] ? 'badge-success' : 'badge-warn' }}">
                {{ $waStatus['connected'] ? 'TERHUBUNG / SESI AKTIF' : 'MENUNGGU PAIRING QR' }}
            </span>
            @if (!empty($waStatus['gateway_status']))
                <span class="muted" style="margin-left:8px;font-size:12px;">({{ $waStatus['gateway_status'] }})</span>
            @endif
        </div>

        @if (!empty($waStatus['connected']) && !empty($waStatus['user']))
            <div style="margin-top:10px;font-size:13px;" class="muted">
                Nomor aktif: <strong>{{ $waStatus['user']['phone'] ?? $waStatus['user']['id'] ?? '-' }}</strong>
                @if (!empty($waStatus['user']['name']))
                    ({{ $waStatus['user']['name'] }})
                @endif
            </div>
        @endif

        @if (!empty($waStatus['qr']))
            <div style="margin-top:16px;">
                <p class="muted">Scan QR berikut melalui aplikasi WhatsApp operasional RideOn (Perangkat Tertaut):</p>
                @if (str_starts_with($waStatus['qr'], 'data:image'))
                    <img src="{{ $waStatus['qr'] }}" alt="WA QR" style="width:220px;height:220px;border:1px solid var(--border);border-radius:12px;">
                @else
                    <pre style="background:#FAF9FF;padding:12px;border-radius:10px;overflow:auto;">{{ $waStatus['qr'] }}</pre>
                @endif
            </div>
        @endif
    </div>
@endif
@endsection
