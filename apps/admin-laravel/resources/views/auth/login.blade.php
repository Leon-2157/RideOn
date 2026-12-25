<!DOCTYPE html>
<html lang="id">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="csrf-token" content="{{ csrf_token() }}">
    <title>Masuk Admin — RideOn Indonesia (Laravel 9)</title>
    <link rel="icon" type="image/png" href="{{ asset('favicon.png') }}">
    <style>
        * { box-sizing: border-box; }
        body {
            margin: 0;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
            background: linear-gradient(135deg, #17152B 0%, #372385 55%, #6B48FC 100%);
            padding: 20px;
            color: #17152B;
        }
        .login-card {
            width: 100%;
            max-width: 420px;
            background: #FFFFFF;
            border-radius: 22px;
            padding: 36px 32px;
            box-shadow: 0 24px 60px rgba(10, 8, 26, 0.45);
        }
        .logo-row {
            display: flex;
            align-items: center;
            gap: 12px;
            margin-bottom: 22px;
        }
        .logo-row img {
            width: 46px;
            height: 46px;
            object-fit: contain;
        }
        h1 { margin: 0; font-size: 22px; font-weight: 800; }
        .sub { margin: 2px 0 0; font-size: 13px; color: #64617A; }
        label {
            display: block;
            font-size: 12.5px;
            font-weight: 700;
            color: #3D3956;
            margin-bottom: 6px;
        }
        input {
            width: 100%;
            padding: 11px 14px;
            border-radius: 12px;
            border: 1px solid #DDD8F3;
            font-size: 14px;
            margin-bottom: 16px;
        }
        input:focus {
            outline: 2px solid #EFEAFF;
            border-color: #6B48FC;
        }
        button {
            width: 100%;
            padding: 12px;
            border-radius: 12px;
            border: none;
            background: #6B48FC;
            color: #FFFFFF;
            font-size: 14.5px;
            font-weight: 700;
            cursor: pointer;
            margin-top: 4px;
        }
        button:hover { background: #5432E0; }
        .err {
            background: #FEE2E2;
            color: #991B1B;
            border: 1px solid #FCA5A5;
            padding: 10px 14px;
            border-radius: 10px;
            font-size: 13px;
            margin-bottom: 16px;
            font-weight: 600;
        }
        .foot {
            margin-top: 20px;
            text-align: center;
            font-size: 12px;
            color: #797593;
        }
    </style>
</head>
<body>
<div class="login-card">
    <div class="logo-row">
        <img src="{{ asset('logo_primary.png') }}" alt="RideOn" onerror="this.style.display='none'">
        <div>
            <h1>RideOn Web Admin</h1>
            <p class="sub">Panel Kendali Operasional · Laravel {{ app()->version() }}</p>
        </div>
    </div>

    @if ($errors->any())
        <div class="err">{{ $errors->first() }}</div>
    @endif

    <form method="POST" action="{{ route('login.submit') }}">
        @csrf
        <div>
            <label for="email">Email atau Nomor Telepon Admin</label>
            <input id="email" type="text" name="email" value="{{ old('email', '') }}" placeholder="admin@rideon.my.id" required autofocus autocomplete="username">
        </div>
        <div>
            <label for="password">Kata Sandi</label>
            <input id="password" type="password" name="password" value="" placeholder="Masukkan kata sandi admin" required autocomplete="current-password">
        </div>
        <button type="submit">Masuk ke Dashboard</button>
    </form>

    <div class="foot">
        RideOn Lhokseumawe &amp; Aceh Utara · MySQL &amp; Firebase Connected
    </div>
</div>
</body>
</html>
