<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class EnsureAdminRole
{
    public function handle(Request $request, Closure $next)
    {
        if (!Auth::check()) {
            return redirect()->route('login');
        }

        $user = Auth::user();
        $role = strtoupper((string) $user->role);
        if (!in_array($role, ['ADMIN', 'OWNER'], true) || strtoupper((string) $user->status) !== 'ACTIVE') {
            Auth::logout();
            $request->session()->invalidate();
            $request->session()->regenerateToken();

            return redirect()->route('login')->withErrors([
                'email' => 'Akses ditolak. Hanya akun Admin Operasional atau Owner aktif yang diizinkan.',
            ]);
        }

        return $next($request);
    }
}
