<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class EnsureOwnerRole
{
    public function handle(Request $request, Closure $next)
    {
        if (!Auth::check()) {
            return redirect()->route('login');
        }

        $user = Auth::user();
        if (strtoupper((string) $user->role) !== 'OWNER' || strtoupper((string) $user->status) !== 'ACTIVE') {
            abort(403, 'Akses ditolak. Fitur ini hanya tersedia untuk Owner.');
        }

        return $next($request);
    }
}
