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
        if (Auth::check()) {
            $role = strtoupper((string) Auth::user()->role);
            if ($role === 'OWNER') {
                return redirect()->route('owner.dashboard');
            }
            if ($role === 'ADMIN') {
                return redirect()->route('admin.overview');
            }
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

        if (!$user || !in_array(strtoupper((string) $user->role), ['ADMIN', 'OWNER'], true) || strtoupper((string) $user->status) !== 'ACTIVE') {
            return back()
                ->withInput($request->only('email'))
                ->withErrors(['email' => 'Email/nomor telepon atau kata sandi Admin/Owner tidak sesuai.']);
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

        $defaultRoute = strtoupper((string) $user->role) === 'OWNER'
            ? route('owner.dashboard')
            : route('admin.overview');

        return redirect()->intended($defaultRoute);
    }

    public function logout(Request $request)
    {
        Auth::logout();
        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return redirect()->route('login');
    }
}
