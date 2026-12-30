<?php

namespace App\Services;

use App\Models\Driver;
use App\Models\Mutasi;
use App\Models\Order;
use App\Models\QrisTransaction;
use App\Models\Store;
use App\Models\SystemSetting;
use App\Models\User;
use App\Models\Wallet;
use App\Models\WalletTransaction;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

class MutasiService
{
    /**
     * Memproses webhook notifikasi mutasi masuk dari HP Android (MacroDroid / Forwarder).
     * Menangani seluruh jenis pembayaran RideOn: ORDER_PAYMENT (FlexRide, FlexSend, FlexFood)
     * dan DRIVER_TOPUP (Top-Up Saldo Driver).
     */
    public function processIncoming(array $payload): array
    {
        $rawTitle   = (string) ($payload['title'] ?? $payload['header'] ?? $payload['subject'] ?? '');
        $rawContent = (string) ($payload['content'] ?? $payload['text'] ?? $payload['message'] ?? $payload['body'] ?? $payload['description'] ?? $payload['notification_text'] ?? '');
        $rawPackage = (string) ($payload['package_name'] ?? $payload['package'] ?? $payload['pkg'] ?? '');
        $rawApp     = (string) ($payload['app_name'] ?? $payload['app'] ?? '');
        $rawRefId   = trim((string) ($payload['reference_id'] ?? ''));

        $fullText = trim($rawTitle . ' ' . $rawContent);

        // 1. Parse detail notifikasi
        $parsed = $this->parseNotification($fullText, $rawTitle, $rawPackage, $rawApp);

        if (isset($payload['nominal']) && is_numeric($payload['nominal']) && (float) $payload['nominal'] > 0) {
            $parsed['nominal'] = (float) $payload['nominal'];
        } elseif (isset($payload['amount']) && is_numeric($payload['amount']) && (float) $payload['amount'] > 0) {
            $parsed['nominal'] = (float) $payload['amount'];
        }

        // 2. Simpan rekaman mutasi
        $mutasi = Mutasi::create([
            'app_name'     => $parsed['app_name'],
            'package_name' => $rawPackage ?: null,
            'tipe'         => $parsed['tipe'],
            'nominal'      => $parsed['nominal'],
            'sender'       => $parsed['sender'],
            'title'        => $rawTitle ?: null,
            'content'      => $rawContent ?: $fullText,
            'status'       => 'UNMATCHED',
            'catatan'      => null,
            'raw_payload'  => $payload,
        ]);

        // 3. Abaikan transaksi keluar (Debit) atau nominal 0
        if ($parsed['tipe'] === 'DB' || $parsed['nominal'] <= 0) {
            $catatan = 'Diabaikan: Transaksi keluar/debit atau nominal tidak terdeteksi.';
            if (str_contains($fullText, '[not_text]') || str_contains($fullText, '[not_title]')) {
                $catatan = 'Peringatan: Teks notifikasi berisi placeholder [not_text]. Aktifkan izin Akses Notifikasi untuk MacroDroid.';
                Log::warning('[MutasiService] Placeholder [not_text] terdeteksi.');
            }

            $mutasi->update([
                'status'  => 'IGNORED',
                'catatan' => $catatan,
            ]);

            return [
                'success'   => true,
                'matched'   => false,
                'status'    => 'IGNORED',
                'mutasi_id' => $mutasi->id,
                'message'   => $catatan,
            ];
        }

        // 4. Deteksi duplikat (notifikasi sama persis sudah MATCHED dalam 5 menit terakhir)
        $isDuplicate = Mutasi::where('id', '!=', $mutasi->id)
            ->where('app_name', $parsed['app_name'])
            ->where('nominal', $parsed['nominal'])
            ->where('content', $rawContent ?: $fullText)
            ->where('status', 'MATCHED')
            ->where('created_at', '>=', Carbon::now()->subMinutes(5))
            ->exists();

        if ($isDuplicate && $rawRefId === '') {
            $mutasi->update([
                'status'  => 'DUPLICATE',
                'catatan' => 'Duplikat: Notifikasi serupa sudah dicocokkan dalam 5 menit terakhir.',
            ]);

            return [
                'success'   => true,
                'matched'   => false,
                'status'    => 'DUPLICATE',
                'mutasi_id' => $mutasi->id,
                'nominal'   => $parsed['nominal'],
                'message'   => 'Mutasi terdeteksi duplikat dan tidak diproses ulang.',
            ];
        }

        // 5. Cari transaksi QRIS pending (ORDER_PAYMENT / DRIVER_TOPUP)
        $qrisTx = $this->findMatchingQrisTransaction((float) $parsed['nominal'], $rawRefId);
        if ($qrisTx) {
            $result = $this->confirmQrisTransactionPayment($qrisTx, $mutasi, 'mutasi-auto:' . $parsed['app_name']);
            return [
                'success'      => true,
                'matched'      => true,
                'status'       => 'MATCHED',
                'mutasi_id'    => $mutasi->id,
                'reference_id' => $qrisTx->reference_id,
                'purpose'      => $qrisTx->purpose,
                'order_id'     => $qrisTx->order_id,
                'nominal'      => $parsed['nominal'],
                'message'      => $result['message'],
            ];
        }

        // 6. Fallback: cari order pending langsung di tabel orders
        $order = $this->findMatchingOrder((float) $parsed['nominal']);
        if ($order) {
            $this->confirmOrderPayment($order, $mutasi, 'mutasi-auto:' . $parsed['app_name']);
            return [
                'success'   => true,
                'matched'   => true,
                'status'    => 'MATCHED',
                'mutasi_id' => $mutasi->id,
                'order_id'  => $order->id,
                'order_code'=> $order->order_code,
                'nominal'   => $parsed['nominal'],
                'message'   => "Sukses! Pesanan {$order->order_code} berhasil diverifikasi otomatis lunas.",
            ];
        }

        $mutasi->update([
            'status'  => 'UNMATCHED',
            'catatan' => 'Belum ada transaksi QRIS atau pesanan pending dengan nominal Rp ' . number_format($parsed['nominal'], 0, ',', '.'),
        ]);

        return [
            'success'   => true,
            'matched'   => false,
            'status'    => 'UNMATCHED',
            'mutasi_id' => $mutasi->id,
            'nominal'   => $parsed['nominal'],
            'message'   => 'Mutasi berhasil disimpan. Menunggu transaksi QRIS/pesanan dengan nominal yang sesuai.',
        ];
    }

    public function parseNotification(string $content, string $title = '', string $packageName = '', string $appName = ''): array
    {
        $normalized = strtolower($content . ' ' . $title . ' ' . $packageName . ' ' . $appName);

        // Deteksi Provider (cek bank/e-wallet spesifik sebelum 'dana' agar frasa "dana masuk" tidak salah terdeteksi)
        $app = 'DANA';
        if (str_contains($normalized, 'bsi') || str_contains($normalized, 'byond') || str_contains($normalized, 'bankbsi')) {
            $app = 'BSI';
        } elseif (str_contains($normalized, 'bca') || str_contains($normalized, 'mybca') || str_contains($normalized, 'm-transfer')) {
            $app = 'BCA';
        } elseif (str_contains($normalized, 'gopay') || str_contains($normalized, 'gojek')) {
            $app = 'GOPAY';
        } elseif (str_contains($normalized, 'shopee') || str_contains($normalized, 'seabank')) {
            $app = 'SHOPEEPAY';
        } elseif (str_contains($normalized, 'mandiri') || str_contains($normalized, 'livin')) {
            $app = 'MANDIRI';
        } elseif (str_contains($normalized, 'bri') || str_contains($normalized, 'brimo')) {
            $app = 'BRI';
        } elseif (str_contains($normalized, 'bni')) {
            $app = 'BNI';
        } elseif (str_contains($normalized, 'ovo')) {
            $app = 'OVO';
        } elseif (str_contains($normalized, 'dana')) {
            $app = 'DANA';
        } elseif (!empty($appName)) {
            $app = strtoupper($appName);
        }

        // Deteksi Kredit vs Debit
        $debitKeywords = [
            'melakukan pembayaran', 'pembayaran ke', 'transfer ke', 'bayar ke', 'pengeluaran', 'debet',
            'debit', 'pulsa berhasil', 'berhasil bayar', 'kamu telah bayar', 'telah bayar',
            'berhasil kirim', 'kirim uang', 'terpotong', 'tagihan berhasil dibayar',
        ];

        $tipe = 'CR';
        foreach ($debitKeywords as $dk) {
            if (str_contains($normalized, $dk)) {
                $tipe = 'DB';
                break;
            }
        }

        // Ekstraksi Nominal Rupiah
        $nominal = 0.0;

        if (preg_match('/(?:rp\.?|idr)\s*([0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{2})?|[0-9]+)/i', $content, $m)) {
            $cleanNom = preg_replace('/[,.]00$/', '', $m[1]) ?? $m[1];
            $cleanNom = preg_replace('/[^0-9]/', '', (string) $cleanNom) ?? '0';
            $nominal = (float) $cleanNom;
        }

        if ($nominal <= 0 && preg_match('/(?:sebesar|sejumlah|nominal|terima|diterima|masuk)\s*[:=]?\s*(?:rp\.?)?\s*([0-9\.,]+)/i', $content, $m)) {
            $cleanNom = preg_replace('/[,.]00$/', '', $m[1]) ?? $m[1];
            $cleanNom = preg_replace('/[^0-9]/', '', (string) $cleanNom) ?? '0';
            $nominal = (float) $cleanNom;
        }

        if ($nominal <= 0 && preg_match('/(?:uang masuk|menerima|terima uang|transfer masuk)\s*(?:sebesar)?\s*(?:rp\.?)?\s*([0-9\.,]+)/i', $normalized, $m)) {
            $cleanNom = preg_replace('/[,.]00$/', '', $m[1]) ?? $m[1];
            $cleanNom = preg_replace('/[^0-9]/', '', (string) $cleanNom) ?? '0';
            $nominal = (float) $cleanNom;
        }

        // Ekstraksi Pengirim (opsional)
        $sender = null;
        if (preg_match('/(?:dari|pengirim)\s+([A-Za-z0-9\s\.\,\'\-]+?)(?:\s+via|\s+sebesar|\s+ke|\s+berhasil|\.|\;|$)/i', $content, $sm)) {
            $sender = trim($sm[1]);
        }

        return [
            'app_name' => $app,
            'tipe'     => $tipe,
            'nominal'  => $nominal,
            'sender'   => $sender,
        ];
    }

    public function findMatchingQrisTransaction(float $nominal, string $referenceId = ''): ?QrisTransaction
    {
        if (!Schema::hasTable('qris_transactions')) {
            return null;
        }

        if ($referenceId !== '') {
            return QrisTransaction::where('reference_id', $referenceId)
                ->where('status', 'PENDING')
                ->first();
        }

        $windowMinutes = (int) config('mutasi.match_window_minutes', 1440);
        $since = Carbon::now()->subMinutes($windowMinutes);

        return QrisTransaction::where('amount', (int) round($nominal))
            ->where('status', 'PENDING')
            ->where('created_at', '>=', $since)
            ->orderByDesc('created_at')
            ->first();
    }

    public function findMatchingOrder(float $nominal): ?Order
    {
        if (!Schema::hasTable('orders')) {
            return null;
        }

        $windowMinutes = (int) config('mutasi.match_window_minutes', 1440);
        $since = Carbon::now()->subMinutes($windowMinutes);

        return Order::where('total_customer_pay', (int) round($nominal))
            ->whereIn('payment_status', ['UNPAID', 'PENDING'])
            ->where('status', '!=', 'CANCELLED')
            ->where('created_at', '>=', $since)
            ->orderByDesc('created_at')
            ->first();
    }

    /**
     * Konfirmasi pembayaran QrisTransaction (ORDER_PAYMENT atau DRIVER_TOPUP) secara atomik.
     */
    public function confirmQrisTransactionPayment(QrisTransaction $tx, Mutasi $mutasi, string $verifiedBy = 'mutasi-auto'): array
    {
        $walletBalanceAfter = null;
        $orderCode = '';

        DB::transaction(function () use ($tx, $mutasi, $verifiedBy, &$walletBalanceAfter, &$orderCode) {
            $locked = QrisTransaction::where('id', $tx->id)->lockForUpdate()->first();
            if (!$locked || $locked->status === 'PAID') {
                return;
            }

            $locked->update([
                'status'      => 'PAID',
                'paid_at'     => now(),
                'verified_by' => $verifiedBy,
            ]);

            if ($locked->purpose === 'DRIVER_TOPUP') {
                $walletBalanceAfter = $this->creditDriverWallet(
                    $locked->user_id,
                    (int) $locked->amount,
                    $locked->reference_id,
                    $verifiedBy
                );
                $catatan = "Otomatis cocok dengan Top-Up Driver QRIS {$locked->reference_id}.";
            } elseif ($locked->purpose === 'STORE_TOPUP') {
                $walletBalanceAfter = $this->creditStoreWallet(
                    $locked->user_id,
                    (int) $locked->amount,
                    $locked->reference_id,
                    $verifiedBy
                );
                $catatan = "Otomatis cocok dengan Top-Up Toko QRIS {$locked->reference_id}.";
            } elseif ($locked->purpose === 'CUSTOMER_TOPUP') {
                $walletBalanceAfter = $this->creditCustomerWallet(
                    $locked->user_id,
                    (int) $locked->amount,
                    $locked->reference_id,
                    $verifiedBy
                );
                $catatan = "Otomatis cocok dengan Top-Up Dompet Customer QRIS {$locked->reference_id}.";
            } else {
                if ($locked->order_id) {
                    $order = Order::find($locked->order_id);
                    if ($order) {
                        $orderCode = $order->order_code;
                        $this->markOrderPaid($order);
                    }
                }
                $label = $orderCode !== '' ? "Pesanan {$orderCode} ({$locked->reference_id})" : "QRIS {$locked->reference_id}";
                $catatan = "Otomatis cocok dengan {$label}.";
            }

            $mutasi->update([
                'order_id'            => $locked->order_id,
                'qris_transaction_id' => $locked->id,
                'status'              => 'MATCHED',
                'catatan'             => $catatan,
            ]);
        });

        $this->notifyRideonInternal(
            $tx->order_id,
            $tx->reference_id,
            $tx->purpose,
            $tx->user_id,
            (int) $tx->amount,
            $walletBalanceAfter
        );

        $waLabel = $orderCode !== '' ? $orderCode : $tx->reference_id;
        $this->sendWaNotifications(
            $tx->purpose,
            $waLabel,
            (int) $tx->amount,
            $tx->user_id,
            $mutasi->app_name
        );

        if ($tx->purpose === 'DRIVER_TOPUP') {
            return ['message' => "Sukses! Top-Up Driver {$tx->reference_id} sebesar Rp " . number_format((float) $tx->amount, 0, ',', '.') . ' berhasil diverifikasi otomatis lunas.'];
        }
        if ($tx->purpose === 'STORE_TOPUP') {
            return ['message' => "Sukses! Top-Up Toko {$tx->reference_id} sebesar Rp " . number_format((float) $tx->amount, 0, ',', '.') . ' berhasil diverifikasi otomatis lunas.'];
        }
        if ($tx->purpose === 'CUSTOMER_TOPUP') {
            return ['message' => "Sukses! Top-Up Dompet Customer {$tx->reference_id} sebesar Rp " . number_format((float) $tx->amount, 0, ',', '.') . ' berhasil diverifikasi otomatis lunas.'];
        }

        $label = $orderCode !== '' ? $orderCode : $tx->reference_id;
        return ['message' => "Sukses! Pembayaran QRIS {$label} berhasil diverifikasi otomatis lunas."];
    }

    public function confirmOrderPayment(Order $order, Mutasi $mutasi, string $verifiedBy = 'mutasi-auto'): void
    {
        DB::transaction(function () use ($order, $mutasi) {
            $locked = Order::where('id', $order->id)->lockForUpdate()->first();
            if (!$locked) {
                return;
            }
            $this->markOrderPaid($locked);

            $mutasi->update([
                'order_id' => $locked->id,
                'status'   => 'MATCHED',
                'catatan'  => "Otomatis cocok dengan Pesanan {$locked->order_code}.",
            ]);
        });

        $this->notifyRideonInternal(
            $order->id,
            'MUTASI-' . $mutasi->id,
            'ORDER_PAYMENT',
            $order->customer_id,
            (int) $mutasi->nominal,
            null
        );

        $this->sendWaNotifications(
            'ORDER_PAYMENT',
            $order->order_code,
            (int) $mutasi->nominal,
            $order->customer_id,
            $mutasi->app_name
        );
    }

    protected function markOrderPaid(Order $order): void
    {
        $nextStatus = $order->status;
        if ($order->status === 'CREATED') {
            $nextStatus = $order->service_type === 'FLEX_FOOD'
                ? 'WAITING_STORE_CONFIRM'
                : 'SEARCHING_DRIVER';
        }

        $order->update([
            'payment_method' => 'QRIS',
            'payment_status' => 'PAID',
            'status'         => $nextStatus,
        ]);
    }

    protected function creditDriverWallet(string $userOrDriverId, int $amount, string $referenceId, string $actor): ?int
    {
        $driver = Driver::where('user_id', $userOrDriverId)
            ->orWhere('id', $userOrDriverId)
            ->first();

        $ownerId = $driver ? $driver->id : $userOrDriverId;

        $wallet = Wallet::where('owner_type', 'DRIVER')
            ->where('owner_id', $ownerId)
            ->lockForUpdate()
            ->first();

        if (!$wallet) {
            $wallet = Wallet::create([
                'id'         => (string) Str::uuid(),
                'owner_type' => 'DRIVER',
                'owner_id'   => $ownerId,
                'balance'    => 0,
                'updated_at' => now(),
            ]);
        }

        $before = (int) $wallet->balance;
        $after = $before + $amount;
        $wallet->update([
            'balance'    => $after,
            'updated_at' => now(),
        ]);

        WalletTransaction::create([
            'id'             => (string) Str::uuid(),
            'wallet_id'      => $wallet->id,
            'tx_type'        => 'TOPUP_QRIS',
            'amount'         => $amount,
            'balance_before' => $before,
            'balance_after'  => $after,
            'reference_type' => 'QRIS_TRANSACTION',
            'reference_id'   => $referenceId,
            'description'    => "Top-Up Saldo Deposit QRIS ({$referenceId})",
            'actor_user_id'  => $actor,
            'approved_by'    => $actor,
            'created_at'     => now(),
        ]);

        return $after;
    }

    protected function creditStoreWallet(string $userOrStoreId, int $amount, string $referenceId, string $actor): ?int
    {
        $store = Store::where('user_id', $userOrStoreId)
            ->orWhere('id', $userOrStoreId)
            ->first();

        $ownerId = $store ? $store->id : $userOrStoreId;

        $wallet = Wallet::where('owner_type', 'STORE')
            ->where('owner_id', $ownerId)
            ->lockForUpdate()
            ->first();

        if (!$wallet) {
            $wallet = Wallet::create([
                'id'         => (string) Str::uuid(),
                'owner_type' => 'STORE',
                'owner_id'   => $ownerId,
                'balance'    => 0,
                'updated_at' => now(),
            ]);
        }

        $before = (int) $wallet->balance;
        $after = $before + $amount;
        $wallet->update([
            'balance'    => $after,
            'updated_at' => now(),
        ]);

        WalletTransaction::create([
            'id'             => (string) Str::uuid(),
            'wallet_id'      => $wallet->id,
            'tx_type'        => 'TOPUP_QRIS',
            'amount'         => $amount,
            'balance_before' => $before,
            'balance_after'  => $after,
            'reference_type' => 'QRIS_TRANSACTION',
            'reference_id'   => $referenceId,
            'description'    => "Top-Up Saldo Toko QRIS ({$referenceId})",
            'actor_user_id'  => $actor,
            'approved_by'    => $actor,
            'created_at'     => now(),
        ]);

        return $after;
    }

    protected function creditCustomerWallet(string $userId, int $amount, string $referenceId, string $actor): ?int
    {
        $wallet = Wallet::where('owner_type', 'CUSTOMER')
            ->where('owner_id', $userId)
            ->lockForUpdate()
            ->first();

        if (!$wallet) {
            $wallet = Wallet::create([
                'id'         => (string) Str::uuid(),
                'owner_type' => 'CUSTOMER',
                'owner_id'   => $userId,
                'balance'    => 0,
                'updated_at' => now(),
            ]);
        }

        $before = (int) $wallet->balance;
        $after = $before + $amount;
        $wallet->update([
            'balance'    => $after,
            'updated_at' => now(),
        ]);

        WalletTransaction::create([
            'id'             => (string) Str::uuid(),
            'wallet_id'      => $wallet->id,
            'tx_type'        => 'TOPUP_QRIS',
            'amount'         => $amount,
            'balance_before' => $before,
            'balance_after'  => $after,
            'reference_type' => 'QRIS_TRANSACTION',
            'reference_id'   => $referenceId,
            'description'    => "Top-Up Saldo Dompet RideOn QRIS ({$referenceId})",
            'actor_user_id'  => $actor,
            'approved_by'    => $actor,
            'created_at'     => now(),
        ]);

        return $after;
    }

    /**
     * Beri tahu layanan internal Go rideon-api agar dispatch RTDB/FCM/notifikasi langsung berjalan.
     */
    protected function notifyRideonInternal(?string $orderId, string $referenceId, string $purpose, string $userId, int $amount, ?int $walletBalanceAfter): void
    {
        $baseUrl = (string) (config('services.rideon.internal_api_base_url') ?: config('services.rideon.api_base_url'));
        $secret = (string) (config('services.rideon.payg_secret') ?: config('mutasi.webhook_secret'));

        if ($baseUrl === '' || $secret === '') {
            return;
        }

        try {
            $payload = [
                'reference_id'   => $referenceId,
                'purpose'        => $purpose,
                'user_id'        => $userId,
                'amount'         => $amount,
                'just_confirmed' => true,
            ];
            if ($orderId) {
                $payload['order_id'] = $orderId;
            }
            if ($walletBalanceAfter !== null) {
                $payload['wallet_balance_after'] = $walletBalanceAfter;
            }

            Http::timeout(4)
                ->withHeaders(['X-PayG-Secret' => $secret])
                ->post(rtrim($baseUrl, '/') . '/v1/internal/qris-paid', $payload);
        } catch (\Throwable $e) {
            Log::warning('[MutasiService] Gagal mengirim hook internal ke rideon-api: ' . $e->getMessage());
        }
    }

    /**
     * Kirim notifikasi WhatsApp otomatis ke nomor tujuan pembayaran & pengguna ketika flag aktif.
     */
    protected function sendWaNotifications(string $purpose, string $label, int $amount, ?string $userId, ?string $appName = null): void
    {
        if (!config('mutasi.send_wa_notification')) {
            return;
        }

        $waBaseUrl = rtrim((string) config('services.rideon.wa_base_url'), '/');
        $waSecret = (string) config('services.rideon.wa_secret');
        if ($waBaseUrl === '' || $waSecret === '') {
            return;
        }

        $targets = [];
        $receiverPhone = '';
        if (Schema::hasTable('system_settings')) {
            $receiverPhone = (string) (SystemSetting::where('key', 'payment_notify_phone')->value('value') ?? '');
        }
        if (trim($receiverPhone) === '') {
            $receiverPhone = (string) config('mutasi.notify_phone', '');
        }
        if (trim($receiverPhone) !== '') {
            $targets[] = trim($receiverPhone);
        }

        if ($userId && Schema::hasTable('users')) {
            $userPhone = (string) (User::where('id', $userId)->value('phone') ?? '');
            if (trim($userPhone) !== '') {
                $targets[] = trim($userPhone);
            }
        }

        $targets = array_values(array_unique(array_filter($targets)));
        if (empty($targets)) {
            return;
        }

        $formattedAmount = number_format($amount, 0, ',', '.');
        $provider = $appName ? strtoupper($appName) : 'QRIS';
        if ($purpose === 'DRIVER_TOPUP') {
            $message = "[RideOn {$provider}] Top-Up Driver {$label} sebesar Rp {$formattedAmount} telah diterima dan terverifikasi lunas.";
        } elseif ($purpose === 'STORE_TOPUP') {
            $message = "[RideOn {$provider}] Top-Up Toko {$label} sebesar Rp {$formattedAmount} telah diterima dan terverifikasi lunas.";
        } elseif ($purpose === 'CUSTOMER_TOPUP') {
            $message = "[RideOn {$provider}] Top-Up Dompet RideOn {$label} sebesar Rp {$formattedAmount} telah diterima dan terverifikasi lunas.";
        } else {
            $message = "[RideOn {$provider}] Pembayaran {$label} sebesar Rp {$formattedAmount} telah diterima dan terverifikasi lunas.";
        }

        foreach ($targets as $phone) {
            try {
                Http::timeout(4)
                    ->withHeaders(['X-Gateway-Secret' => $waSecret])
                    ->post($waBaseUrl . '/send', [
                        'target'  => $phone,
                        'message' => $message,
                    ]);
            } catch (\Throwable $e) {
                Log::warning('[MutasiService] Gagal mengirim notif WA pembayaran: ' . $e->getMessage());
            }
        }
    }
}
