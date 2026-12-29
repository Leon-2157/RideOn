<?php

namespace App\Services;

use App\Models\User;
use Illuminate\Http\Client\Response;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Http;

class RideOnBackendService
{
    public function baseUrl(): string
    {
        $internal = trim((string) config('services.rideon.internal_api_base_url'));
        if ($internal !== '') {
            return rtrim($internal, '/');
        }
        return rtrim((string) config('services.rideon.api_base_url', 'http://localhost:8088'), '/');
    }

    public function publicBaseUrl(): string
    {
        return rtrim((string) config('services.rideon.api_base_url', 'http://localhost:8088'), '/');
    }

    public function mintAdminJwt(?User $user = null): string
    {
        $sessionJwt = session('admin_jwt');
        if (is_string($sessionJwt) && substr_count($sessionJwt, '.') === 2) {
            return $sessionJwt;
        }

        $secret = (string) config('services.rideon.jwt_secret');
        $header = $this->base64UrlEncode(json_encode(['alg' => 'HS256', 'typ' => 'JWT']));
        $payload = $this->base64UrlEncode(json_encode([
            'sub' => $user?->id ?? '00000000-0000-4000-8000-000000000001',
            'user_id' => $user?->id ?? '00000000-0000-4000-8000-000000000001',
            'email' => $user?->email ?? 'admin@rideon.my.id',
            'role' => 'ADMIN',
            'iat' => time(),
            'exp' => time() + 86400,
        ]));
        $sig = $this->base64UrlEncode(hash_hmac('sha256', "{$header}.{$payload}", $secret, true));

        return "{$header}.{$payload}.{$sig}";
    }

    public function request(string $method, string $path, array $payload = [], array $headers = []): ?Response
    {
        if (app()->environment('testing')) {
            return null;
        }

        $url = $this->baseUrl() . '/' . ltrim($path, '/');
        $token = $this->mintAdminJwt(auth()->user());

        try {
            $req = Http::timeout(3)
                ->acceptJson()
                ->withToken($token)
                ->withHeaders($headers);

            $upper = strtoupper($method);
            return match ($upper) {
                'GET' => $req->get($url, $payload),
                'POST' => $req->post($url, $payload),
                'PUT' => $req->put($url, $payload),
                'PATCH' => $req->patch($url, $payload),
                'DELETE' => $req->delete($url, $payload),
                default => null,
            };
        } catch (\Throwable $e) {
            return null;
        }
    }

    public function uploadFile(UploadedFile $file, string $category = 'promo'): ?array
    {
        $url = $this->baseUrl() . '/v1/upload';
        $token = $this->mintAdminJwt(auth()->user());

        try {
            $stream = fopen($file->getRealPath(), 'r');
            if ($stream === false) {
                return null;
            }
            $response = Http::timeout(15)
                ->acceptJson()
                ->withToken($token)
                ->attach('file', $stream, $file->getClientOriginalName())
                ->post($url, ['category' => $category]);

            if ($response->successful()) {
                $data = $response->json();
                return is_array($data) ? $data : null;
            }
            return null;
        } catch (\Throwable $e) {
            return null;
        }
    }

    /**
     * Encrypts plaintext API key with AES-256-GCM matching Go services/ai-service/internal/crypto/aesgcm.go
     * Format: base64(12-byte-nonce || ciphertext || 16-byte-tag)
     */
    public function encryptApiKey(string $plaintext): string
    {
        $trimmed = trim($plaintext);
        if ($trimmed === '') {
            return '';
        }

        $key = $this->normalizeAesKey((string) config('services.rideon.ai_encryption_key'));
        $nonce = random_bytes(12);
        $tag = '';
        $ciphertext = openssl_encrypt($trimmed, 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $nonce, $tag, '', 16);
        if ($ciphertext === false) {
            throw new \RuntimeException('Failed to encrypt API key with AES-256-GCM');
        }

        return base64_encode($nonce . $ciphertext . $tag);
    }

    public function decryptApiKey(?string $encoded): string
    {
        $trimmed = trim((string) $encoded);
        if ($trimmed === '') {
            return '';
        }

        try {
            $key = $this->normalizeAesKey((string) config('services.rideon.ai_encryption_key'));
            $raw = base64_decode($trimmed, true);
            if ($raw === false || strlen($raw) < 28) {
                return '';
            }
            $nonce = substr($raw, 0, 12);
            $tag = substr($raw, -16);
            $ciphertext = substr($raw, 12, -16);
            $plain = openssl_decrypt($ciphertext, 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $nonce, $tag);
            return $plain === false ? '' : $plain;
        } catch (\Throwable $e) {
            return '';
        }
    }

    public function maskApiKey(?string $encrypted): string
    {
        $trimmed = trim((string) $encrypted);
        if ($trimmed === '') {
            return '****';
        }

        $plain = $this->decryptApiKey($trimmed);
        if ($plain === '' || strlen($plain) <= 8) {
            return '****';
        }

        return substr($plain, 0, 4) . '****' . substr($plain, -4);
    }

    public function resolveMediaUrl(?string $url): ?string
    {
        $u = trim((string) $url);
        if ($u === '') {
            return null;
        }
        if (str_starts_with($u, 'http://') || str_starts_with($u, 'https://') || str_starts_with($u, 'data:')) {
            return $u;
        }
        return $this->publicBaseUrl() . '/' . ltrim($u, '/');
    }

    private function normalizeAesKey(string $raw): string
    {
        $trimmed = trim($raw);
        if (strlen($trimmed) === 32) {
            return $trimmed;
        }
        if (strlen($trimmed) === 64 && ctype_xdigit($trimmed)) {
            $bin = hex2bin($trimmed);
            if ($bin !== false && strlen($bin) === 32) {
                return $bin;
            }
        }
        return str_pad(substr($trimmed, 0, 32), 32, '0');
    }

    private function base64UrlEncode(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }
}
