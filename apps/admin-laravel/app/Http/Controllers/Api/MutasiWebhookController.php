<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\MutasiService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;

class MutasiWebhookController extends Controller
{
    public function __construct(protected MutasiService $mutasiService)
    {
    }

    /**
     * POST /api/webhook/mutasi
     */
    public function handle(Request $request)
    {
        $configuredSecret = (string) (config('mutasi.webhook_secret') ?: config('services.rideon.payg_secret'));

        $candidates = array_filter([
            (string) $request->header('X-Webhook-Secret', ''),
            (string) $request->header('X-PayG-Secret', ''),
            (string) $request->bearerToken(),
            (string) $request->input('secret', ''),
            (string) $request->query('secret', ''),
        ], static fn (string $v): bool => $v !== '');

        $authorized = $configuredSecret === '';
        if (!$authorized) {
            foreach ($candidates as $candidate) {
                if (hash_equals($configuredSecret, trim($candidate))) {
                    $authorized = true;
                    break;
                }
            }
        }

        if (!$authorized) {
            Log::warning('[MutasiWebhookController] Unauthorized request', [
                'ip' => $request->ip(),
            ]);

            return response()->json([
                'success' => false,
                'message' => 'Unauthorized: Secret key webhook tidak valid.',
            ], 401);
        }

        $payload = $request->isJson() ? $request->json()->all() : $request->all();

        if (empty($payload)) {
            return response()->json([
                'success' => false,
                'message' => 'Payload kosong.',
            ], 400);
        }

        try {
            $result = $this->mutasiService->processIncoming($payload);
            return response()->json($result, 200);
        } catch (\Throwable $e) {
            Log::error('[MutasiWebhookController] Error: ' . $e->getMessage());
            return response()->json([
                'success' => false,
                'message' => 'Terjadi kesalahan internal server.',
            ], 500);
        }
    }
}
