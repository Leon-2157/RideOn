<!DOCTYPE html>
<html lang="id">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="csrf-token" content="{{ csrf_token() }}">
    <title>@yield('title', 'Dashboard') — RideOn Admin (Laravel 9)</title>
    <link rel="icon" type="image/png" href="{{ asset('favicon.png') }}">
    <style>
        :root {
            --primary: #6B48FC;
            --primary-dark: #5432E0;
            --primary-soft: #EFEAFF;
            --ink: #17152B;
            --ink-soft: #262344;
            --muted: #64617A;
            --bg: #F6F5FC;
            --card: #FFFFFF;
            --border: #E6E2F5;
            --success: #16A34A;
            --success-bg: #DCFCE7;
            --warn: #D97706;
            --warn-bg: #FEF3C7;
            --danger: #DC2626;
            --danger-bg: #FEE2E2;
            --info: #2563EB;
            --info-bg: #DBEAFE;
        }
        * { box-sizing: border-box; }
        body {
            margin: 0;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
            background: var(--bg);
            color: var(--ink);
            line-height: 1.5;
        }
        a { color: inherit; text-decoration: none; }
        .layout {
            display: flex;
            min-height: 100vh;
        }
        .sidebar {
            width: 260px;
            background: linear-gradient(180deg, #17152B 0%, #211D3F 100%);
            color: #FFFFFF;
            display: flex;
            flex-direction: column;
            flex-shrink: 0;
            position: sticky;
            top: 0;
            height: 100vh;
            overflow-y: auto;
        }
        .brand {
            padding: 22px 20px 18px;
            border-bottom: 1px solid rgba(255,255,255,0.08);
            display: flex;
            align-items: center;
            gap: 12px;
        }
        .brand img {
            width: 38px;
            height: 38px;
            border-radius: 10px;
            object-fit: contain;
            background: rgba(255,255,255,0.1);
            padding: 4px;
        }
        .brand-title {
            font-weight: 800;
            font-size: 17px;
            letter-spacing: 0.2px;
        }
        .brand-sub {
            font-size: 11px;
            color: #BDB7E3;
            display: block;
        }
        .nav-group {
            padding: 14px 12px 6px;
        }
        .nav-label {
            font-size: 11px;
            text-transform: uppercase;
            letter-spacing: 0.8px;
            color: #9690BE;
            padding: 0 10px 8px;
            font-weight: 700;
        }
        .nav-link {
            display: flex;
            align-items: center;
            justify-content: space-between;
            padding: 10px 12px;
            border-radius: 10px;
            color: #DDD9F7;
            font-size: 14px;
            font-weight: 500;
            margin-bottom: 4px;
            transition: background 0.15s, color 0.15s;
        }
        .nav-link:hover {
            background: rgba(255,255,255,0.08);
            color: #FFFFFF;
        }
        .nav-link.active {
            background: var(--primary);
            color: #FFFFFF;
            font-weight: 700;
            box-shadow: 0 6px 16px rgba(107, 72, 252, 0.35);
        }
        .sidebar-footer {
            margin-top: auto;
            padding: 16px;
            border-top: 1px solid rgba(255,255,255,0.08);
            font-size: 12px;
            color: #ABA5D1;
        }
        .content-wrap {
            flex: 1;
            min-width: 0;
            display: flex;
            flex-direction: column;
        }
        .topbar {
            background: var(--card);
            border-bottom: 1px solid var(--border);
            padding: 14px 28px;
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 16px;
        }
        .topbar-title h1 {
            margin: 0;
            font-size: 20px;
            font-weight: 800;
        }
        .topbar-title p {
            margin: 2px 0 0;
            font-size: 13px;
            color: var(--muted);
        }
        .topbar-right {
            display: flex;
            align-items: center;
            gap: 12px;
        }
        .user-pill {
            background: var(--primary-soft);
            color: var(--primary-dark);
            padding: 6px 12px;
            border-radius: 999px;
            font-size: 13px;
            font-weight: 600;
        }
        .main-body {
            padding: 24px 28px 48px;
            max-width: 1440px;
            width: 100%;
        }
        .grid {
            display: grid;
            gap: 16px;
        }
        .grid-4 { grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); }
        .grid-3 { grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); }
        .grid-2 { grid-template-columns: repeat(auto-fit, minmax(380px, 1fr)); }
        .card {
            background: var(--card);
            border: 1px solid var(--border);
            border-radius: 16px;
            padding: 20px;
            box-shadow: 0 4px 14px rgba(23, 21, 43, 0.03);
        }
        .card-header {
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 12px;
            margin-bottom: 16px;
            flex-wrap: wrap;
        }
        .card-title {
            margin: 0;
            font-size: 16px;
            font-weight: 700;
        }
        .kpi-label {
            font-size: 12px;
            font-weight: 600;
            color: var(--muted);
            text-transform: uppercase;
            letter-spacing: 0.4px;
        }
        .kpi-value {
            font-size: 26px;
            font-weight: 800;
            margin: 6px 0 4px;
            color: var(--ink);
        }
        .kpi-sub {
            font-size: 12px;
            color: var(--muted);
        }
        .table-wrap {
            overflow-x: auto;
        }
        table {
            width: 100%;
            border-collapse: collapse;
            font-size: 13.5px;
        }
        th {
            text-align: left;
            padding: 11px 12px;
            background: #FAF9FF;
            color: var(--muted);
            font-weight: 700;
            font-size: 12px;
            text-transform: uppercase;
            letter-spacing: 0.4px;
            border-bottom: 1px solid var(--border);
        }
        td {
            padding: 12px;
            border-bottom: 1px solid #F0EDF9;
            vertical-align: top;
        }
        tr:hover td { background: #FCFBFF; }
        .badge {
            display: inline-block;
            padding: 3px 9px;
            border-radius: 999px;
            font-size: 11.5px;
            font-weight: 700;
        }
        .badge-success { background: var(--success-bg); color: var(--success); }
        .badge-warn { background: var(--warn-bg); color: var(--warn); }
        .badge-danger { background: var(--danger-bg); color: var(--danger); }
        .badge-info { background: var(--info-bg); color: var(--info); }
        .badge-purple { background: var(--primary-soft); color: var(--primary-dark); }
        .btn {
            display: inline-flex;
            align-items: center;
            justify-content: center;
            gap: 6px;
            padding: 8px 14px;
            border-radius: 10px;
            border: 1px solid transparent;
            font-size: 13px;
            font-weight: 600;
            cursor: pointer;
            transition: opacity 0.15s, background 0.15s;
        }
        .btn-sm { padding: 5px 10px; font-size: 12px; border-radius: 8px; }
        .btn-primary { background: var(--primary); color: #FFFFFF; }
        .btn-primary:hover { background: var(--primary-dark); }
        .btn-success { background: var(--success); color: #FFFFFF; }
        .btn-danger { background: var(--danger); color: #FFFFFF; }
        .btn-outline {
            background: #FFFFFF;
            border-color: var(--border);
            color: var(--ink);
        }
        .btn-outline:hover { background: var(--bg); }
        .tabs {
            display: flex;
            gap: 8px;
            flex-wrap: wrap;
            margin-bottom: 18px;
        }
        .tab-pill {
            padding: 8px 16px;
            border-radius: 999px;
            background: #FFFFFF;
            border: 1px solid var(--border);
            font-size: 13px;
            font-weight: 600;
            color: var(--muted);
        }
        .tab-pill.active {
            background: var(--primary);
            border-color: var(--primary);
            color: #FFFFFF;
        }
        .input, select, textarea {
            padding: 9px 12px;
            border-radius: 10px;
            border: 1px solid var(--border);
            font-size: 13.5px;
            font-family: inherit;
            color: var(--ink);
            background: #FFFFFF;
            width: 100%;
        }
        .input:focus, select:focus, textarea:focus {
            outline: 2px solid var(--primary-soft);
            border-color: var(--primary);
        }
        .form-row {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
            gap: 12px;
            margin-bottom: 12px;
        }
        .form-label {
            display: block;
            font-size: 12px;
            font-weight: 700;
            color: var(--muted);
            margin-bottom: 4px;
        }
        .alert {
            padding: 12px 16px;
            border-radius: 12px;
            margin-bottom: 18px;
            font-size: 13.5px;
            font-weight: 600;
        }
        .alert-success { background: var(--success-bg); color: #14532D; border: 1px solid #86EFAC; }
        .alert-danger { background: var(--danger-bg); color: #7F1D1D; border: 1px solid #FCA5A5; }
        .muted { color: var(--muted); font-size: 12.5px; }
        .inline-form { display: inline-block; margin: 0 2px; }
        @media (max-width: 900px) {
            .layout { flex-direction: column; }
            .sidebar { width: 100%; height: auto; position: static; }
            .main-body { padding: 16px; }
        }
    </style>
    @stack('head')
</head>
<body>
<div class="layout">
    <aside class="sidebar">
        <div class="brand">
            <img src="{{ asset('logo_white.png') }}" alt="RideOn" onerror="this.style.display='none'">
            <div>
                <div class="brand-title">RideOn Admin</div>
                <span class="brand-sub">Laravel {{ app()->version() }} · MySQL</span>
            </div>
        </div>

        <div class="nav-group">
            <div class="nav-label">Utama</div>
            @if (strtoupper((string) (auth()->user()->role ?? '')) === 'OWNER')
                <a href="{{ route('owner.dashboard') }}" class="nav-link {{ request()->routeIs('owner.dashboard') ? 'active' : '' }}">
                    <span>Dashboard Owner</span>
                </a>
            @endif
            <a href="{{ route('admin.overview') }}" class="nav-link {{ request()->routeIs('admin.overview') ? 'active' : '' }}">
                <span>Ringkasan Eksekutif</span>
            </a>
            <a href="{{ route('admin.map') }}" class="nav-link {{ request()->routeIs('admin.map') ? 'active' : '' }}">
                <span>Peta Aktif (RTDB &amp; OSM)</span>
            </a>
            <a href="{{ route('admin.registrations') }}" class="nav-link {{ request()->routeIs('admin.registrations') ? 'active' : '' }}">
                <span>Pendaftaran Mitra</span>
            </a>
        </div>

        <div class="nav-group">
            <div class="nav-label">Basis Data Operasional</div>
            <a href="{{ route('admin.orders') }}" class="nav-link {{ request()->routeIs('admin.orders') ? 'active' : '' }}">
                <span>Data Pesanan</span>
            </a>
            <a href="{{ route('admin.drivers') }}" class="nav-link {{ request()->routeIs('admin.drivers') ? 'active' : '' }}">
                <span>Mitra Driver</span>
            </a>
            <a href="{{ route('admin.attendance') }}" class="nav-link {{ request()->routeIs('admin.attendance') ? 'active' : '' }}">
                <span>Presensi &amp; Piket Driver</span>
            </a>
            <a href="{{ route('admin.stores') }}" class="nav-link {{ request()->routeIs('admin.stores') ? 'active' : '' }}">
                <span>Mitra Toko &amp; Menu</span>
            </a>
            <a href="{{ route('admin.customers') }}" class="nav-link {{ request()->routeIs('admin.customers') ? 'active' : '' }}">
                <span>Data Pelanggan</span>
            </a>
        </div>

        <div class="nav-group">
            <div class="nav-label">Finansial &amp; Tata Kelola</div>
            <a href="{{ route('admin.finance') }}" class="nav-link {{ request()->routeIs('admin.finance') ? 'active' : '' }}">
                <span>Keuangan, QRIS &amp; Klaim</span>
            </a>
            <a href="{{ route('admin.reports') }}" class="nav-link {{ request()->routeIs('admin.reports') ? 'active' : '' }}">
                <span>Laporan Periodik</span>
            </a>
            <a href="{{ route('admin.audit_logs') }}" class="nav-link {{ request()->routeIs('admin.audit_logs') ? 'active' : '' }}">
                <span>Audit Log</span>
            </a>
            <a href="{{ route('admin.settings') }}" class="nav-link {{ request()->routeIs('admin.settings') ? 'active' : '' }}">
                <span>Tarif, Promo, AI &amp; CS</span>
            </a>
        </div>

        <div class="sidebar-footer">
            Ekosistem RideOn Lhokseumawe &amp; Aceh Utara<br>
            1 Firebase · 1 Backend · 1 MySQL DB
        </div>
    </aside>

    <div class="content-wrap">
        <header class="topbar">
            <div class="topbar-title">
                <h1>@yield('page_title', 'Dashboard Operasional')</h1>
                <p>@yield('page_subtitle', 'Pusat kendali ekosistem RideOn terintegrasi MySQL & Firebase')</p>
            </div>
            <div class="topbar-right">
                <span class="user-pill">
                    [{{ strtoupper((string) (auth()->user()->role ?? 'ADMIN')) }}]
                    {{ auth()->user()->name ?? 'Administrator' }} ({{ auth()->user()->email ?? '' }})
                </span>
                <form method="POST" action="{{ route('logout') }}" style="margin:0;">
                    @csrf
                    <button type="submit" class="btn btn-outline btn-sm">Keluar</button>
                </form>
            </div>
        </header>

        <main class="main-body">
            @if (session('status'))
                <div class="alert alert-success">{{ session('status') }}</div>
            @endif

            @if ($errors->any())
                <div class="alert alert-danger">
                    @foreach ($errors->all() as $err)
                        <div>• {{ $err }}</div>
                    @endforeach
                </div>
            @endif

            @yield('content')
        </main>
    </div>
</div>
@stack('scripts')
</body>
</html>
