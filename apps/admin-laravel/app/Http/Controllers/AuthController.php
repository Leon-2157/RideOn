<?php

namespace App\Http\Controllers;

use App\Models\User;
use App\Services\RideOnBackendService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Hash;

class AuthController extends Controller
{
    public function showLogin()
    {
        if (Auth::check() && strtoupper((string) Auth::user()->role) === 'ADMIN') {
            return redirect()->route('admin.overview');
        }

        return view('auth.login');
    }

    public function login(Request $request, RideOnBackendService $backend)
    {
        $credentials = $request->validate([
            'email' => ['required', 'string', 'max:191'],
            'password' => ['required', 'string'],
        ]);

        $identifier = trim($credentials['email']);
        $password = $credentials['password'];

        $user = User::query()
            ->where(function ($q) use ($identifier) {
                $q->where('email', $identifier)->orWhere('phone', $identifier);
            })
            ->first();

        if (!$user || strtoupper((string) $user->role) !== 'ADMIN' || strtoupper((string) $user->status) !== 'ACTIVE') {
            return back()
                ->withInput($request->only('email'))
                ->withErrors(['email' => 'Email/nomor telepon atau kata sandi Admin tidak sesuai.']);
        }

        if (!Hash::check($password, (string) $user->password_hash)) {
            return back()
                ->withInput($request->only('email'))
                ->withErrors(['email' => 'Email/nomor telepon atau kata sandi Admin tidak sesuai.']);
        }

        Auth::login($user);
        $request->session()->regenerate();

        $apiLogin = $backend->request('POST', '/v1/auth/login', [
            'identifier' => $identifier,
            'password' => $password,
        ]);
        if ($apiLogin && $apiLogin->successful() && !empty($apiLogin->json('token'))) {
            session(['admin_jwt' => $apiLogin->json('token')]);
        } else {
            session(['admin_jwt' => $backend->mintAdminJwt($user)]);
        }

        return redirect()->intended(route('admin.overview'));
    }

    public function logout(Request $request)
    {
        Auth::logout();
        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return redirect()->route('login');
    }
}
