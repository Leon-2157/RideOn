<?php

namespace Tests\Feature;

use App\Models\Driver;
use App\Models\Mutasi;
use App\Models\Order;
use App\Models\QrisTransaction;
use App\Models\User;
use App\Models\Wallet;
use App\Models\WalletTransaction;
use App\Services\QrisService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\TestCase;

class MutasiPaymentTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'mutasi.webhook_secret' => 'test-mutasi-secret-xyz',
            'services.rideon.internal_api_base_url' => '',
            'services.rideon.api_base_url' => '',
            'qris.base_string' => '00020101021126660014ID.CO.QRIS.WWW01189360050300000898760215ID10260000123450303UMI5204581253033605802ID5918RIDEON LHOKSEUMAWE6011LHOKSEUMAWE610524351630464CF',
        ]);
        Http::fake();
    }

    public function test_qris_service_generates_valid_dynamic_qris(): void
    {
        $service = new QrisService();
        $payload = $service->generateDynamicQris(50142, 'ORD-TEST1');

        $this->assertTrue($service->validateCrc($payload), 'CRC16 QRIS dinamis harus valid');

        $tags = $service->parse($payload);
        $this->assertSame('12', $tags['01'] ?? null, 'Tag 01 harus 12 (dinamis)');
        $this->assertSame('50142', $tags['54'] ?? null, 'Tag 54 harus sesuai nominal');
        $this->assertSame('RIDEON LHOKSEUMAWE', $service->getMerchantName($payload));
        $this->assertStringContainsString('50142', $payload);
    }

    public function test_webhook_rejects_invalid_secret_and_empty_payload(): void
    {
        $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'DANA',
            'content' => 'Kamu menerima uang Rp 10.000',
        ], ['X-Webhook-Secret' => 'salah'])
            ->assertStatus(401)
            ->assertJson(['success' => false]);

        $this->postJson('/api/webhook/mutasi', [], [
            'X-Webhook-Secret' => 'test-mutasi-secret-xyz',
        ])->assertStatus(400);
    }

    public function test_webhook_ignores_debit_and_placeholder_notifications(): void
    {
        $resDebit = $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'DANA',
            'package_name' => 'id.dana',
            'title' => 'DANA',
            'content' => 'Kamu telah bayar Rp 25.000 ke Merchant ABC.',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz']);

        $resDebit->assertOk()
            ->assertJson(['success' => true, 'matched' => false, 'status' => 'IGNORED']);

        $resPlaceholder = $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'DANA',
            'title' => '[not_title]',
            'content' => '[not_text]',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz']);

        $resPlaceholder->assertOk()
            ->assertJson(['success' => true, 'matched' => false, 'status' => 'IGNORED']);

        $this->assertSame(2, Mutasi::where('status', 'IGNORED')->count());
    }

    public function test_webhook_matches_order_payment_and_transitions_order(): void
    {
        $customer = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'cust-qris@rideon.my.id',
            'name' => 'Budi Customer',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);

        $order = Order::create([
            'id' => (string) Str::uuid(),
            'order_code' => 'ORD-QRIS1',
            'service_type' => 'FLEX_RIDE',
            'customer_id' => $customer->id,
            'vehicle_type' => 'MOTOR',
            'status' => 'CREATED',
            'payment_method' => 'QRIS',
            'payment_status' => 'PENDING',
            'pickup_address' => 'Kampus',
            'pickup_lat' => 5.2041,
            'pickup_lng' => 97.0638,
            'dropoff_address' => 'Kota',
            'dropoff_lat' => 5.2015,
            'dropoff_lng' => 97.0619,
            'total_customer_pay' => 50000,
            'kode_unik' => 142,
        ]);

        $qrisTx = QrisTransaction::create([
            'id' => (string) Str::uuid(),
            'reference_id' => 'QRIS-TEST-001',
            'purpose' => 'ORDER_PAYMENT',
            'order_id' => $order->id,
            'user_id' => $customer->id,
            'base_amount' => 50000,
            'unique_code' => 142,
            'amount' => 50142,
            'qris_payload' => '000201...',
            'status' => 'PENDING',
            'expires_at' => now()->addMinutes(30),
        ]);

        $res = $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'DANA',
            'package_name' => 'id.dana',
            'title' => 'DANA',
            'content' => 'Kamu menerima uang Rp 50.142 dari Budi via QRIS.',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz']);

        $res->assertOk()->assertJson([
            'success' => true,
            'matched' => true,
            'status' => 'MATCHED',
            'reference_id' => 'QRIS-TEST-001',
            'purpose' => 'ORDER_PAYMENT',
            'order_id' => $order->id,
        ]);

        $this->assertSame('PAID', $qrisTx->fresh()->status);
        $this->assertSame('PAID', $order->fresh()->payment_status);
        $this->assertSame('SEARCHING_DRIVER', $order->fresh()->status);
        $this->assertDatabaseHas('mutasis', [
            'qris_transaction_id' => $qrisTx->id,
            'order_id' => $order->id,
            'status' => 'MATCHED',
            'app_name' => 'DANA',
            'sender' => 'Budi',
        ]);

        // Duplicate notification within 5 minutes should be flagged DUPLICATE
        $dup = $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'DANA',
            'package_name' => 'id.dana',
            'title' => 'DANA',
            'content' => 'Kamu menerima uang Rp 50.142 dari Budi via QRIS.',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz']);

        $dup->assertOk()->assertJson([
            'success' => true,
            'matched' => false,
            'status' => 'DUPLICATE',
        ]);
    }

    public function test_webhook_matches_driver_topup_and_credits_wallet(): void
    {
        $driverUser = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'drv-qris@rideon.my.id',
            'name' => 'Andi Driver',
            'role' => 'DRIVER',
            'status' => 'ACTIVE',
        ]);

        $driver = Driver::create([
            'id' => (string) Str::uuid(),
            'user_id' => $driverUser->id,
            'vehicle_type' => 'MOTOR',
            'vehicle_brand' => 'Honda Beat',
            'vehicle_plate' => 'BL 9999 AA',
            'is_online' => true,
        ]);

        $wallet = Wallet::create([
            'id' => (string) Str::uuid(),
            'owner_type' => 'DRIVER',
            'owner_id' => $driver->id,
            'balance' => 10000,
        ]);

        $qrisTx = QrisTransaction::create([
            'id' => (string) Str::uuid(),
            'reference_id' => 'QRIS-TOPUP-001',
            'purpose' => 'DRIVER_TOPUP',
            'order_id' => null,
            'user_id' => $driverUser->id,
            'base_amount' => 50000,
            'unique_code' => 235,
            'amount' => 50235,
            'qris_payload' => '000201...',
            'status' => 'PENDING',
            'expires_at' => now()->addMinutes(30),
        ]);

        $res = $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'BCA',
            'package_name' => 'com.bca',
            'title' => 'm-Transfer',
            'content' => 'Uang masuk sejumlah Rp 50.235 dari Andi.',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz']);

        $res->assertOk()->assertJson([
            'success' => true,
            'matched' => true,
            'status' => 'MATCHED',
            'reference_id' => 'QRIS-TOPUP-001',
            'purpose' => 'DRIVER_TOPUP',
        ]);

        $this->assertSame('PAID', $qrisTx->fresh()->status);
        $this->assertSame(60235, (int) $wallet->fresh()->balance);
        $this->assertSame(1, WalletTransaction::where('wallet_id', $wallet->id)->where('tx_type', 'TOPUP_QRIS')->count());
    }

    public function test_webhook_detects_bsi_byond_even_with_dana_masuk_wording(): void
    {
        $customer = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'cust-bsi@rideon.my.id',
            'name' => 'Siti Customer',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);

        $order = Order::create([
            'id' => (string) Str::uuid(),
            'order_code' => 'ORD-BSI01',
            'service_type' => 'FLEX_RIDE',
            'customer_id' => $customer->id,
            'vehicle_type' => 'MOTOR',
            'status' => 'CREATED',
            'payment_method' => 'QRIS',
            'payment_status' => 'PENDING',
            'pickup_address' => 'Unimal',
            'pickup_lat' => 5.2041,
            'pickup_lng' => 97.0638,
            'dropoff_address' => 'Cunda',
            'dropoff_lat' => 5.2015,
            'dropoff_lng' => 97.0619,
            'total_customer_pay' => 50000,
            'kode_unik' => 142,
        ]);

        $qrisTx = QrisTransaction::create([
            'id' => (string) Str::uuid(),
            'reference_id' => 'QRIS-BSI-001',
            'purpose' => 'ORDER_PAYMENT',
            'order_id' => $order->id,
            'user_id' => $customer->id,
            'base_amount' => 50000,
            'unique_code' => 142,
            'amount' => 50142,
            'qris_payload' => '000201...',
            'status' => 'PENDING',
            'expires_at' => now()->addMinutes(30),
        ]);

        $res = $this->postJson('/api/webhook/mutasi', [
            'package_name' => 'co.id.bankbsi.superapp',
            'title' => 'BYOND by BSI',
            'content' => 'Dana masuk sebesar Rp 50.142 dari transfer QRIS',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz']);

        $res->assertOk()->assertJson([
            'success' => true,
            'matched' => true,
            'status' => 'MATCHED',
            'reference_id' => 'QRIS-BSI-001',
        ]);

        $this->assertSame('PAID', $qrisTx->fresh()->status);
        $this->assertSame('PAID', $order->fresh()->payment_status);
        $this->assertDatabaseHas('mutasis', [
            'qris_transaction_id' => $qrisTx->id,
            'app_name' => 'BSI',
            'status' => 'MATCHED',
        ]);
    }

    public function test_webhook_sends_wa_notification_when_enabled(): void
    {
        config([
            'mutasi.send_wa_notification' => true,
            'mutasi.notify_phone' => '6281234567890',
            'services.rideon.wa_base_url' => 'http://wa-gateway:3100',
            'services.rideon.wa_secret' => 'test-wa-secret',
        ]);

        $customer = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'cust-wa@rideon.my.id',
            'name' => 'Dina Customer',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);

        $order = Order::create([
            'id' => (string) Str::uuid(),
            'order_code' => 'ORD-WA001',
            'service_type' => 'FLEX_RIDE',
            'customer_id' => $customer->id,
            'vehicle_type' => 'MOTOR',
            'status' => 'CREATED',
            'payment_method' => 'QRIS',
            'payment_status' => 'PENDING',
            'pickup_address' => 'Kampus',
            'pickup_lat' => 5.2041,
            'pickup_lng' => 97.0638,
            'dropoff_address' => 'Pasar',
            'dropoff_lat' => 5.2015,
            'dropoff_lng' => 97.0619,
            'total_customer_pay' => 30000,
            'kode_unik' => 211,
        ]);

        QrisTransaction::create([
            'id' => (string) Str::uuid(),
            'reference_id' => 'QRIS-WA-001',
            'purpose' => 'ORDER_PAYMENT',
            'order_id' => $order->id,
            'user_id' => $customer->id,
            'base_amount' => 30000,
            'unique_code' => 211,
            'amount' => 30211,
            'qris_payload' => '000201...',
            'status' => 'PENDING',
            'expires_at' => now()->addMinutes(30),
        ]);

        $this->postJson('/api/webhook/mutasi', [
            'app_name' => 'DANA',
            'package_name' => 'id.dana',
            'title' => 'DANA',
            'content' => 'Kamu menerima uang Rp 30.211 dari Dina via QRIS.',
        ], ['X-Webhook-Secret' => 'test-mutasi-secret-xyz'])->assertOk();

        Http::assertSent(function ($request) {
            return $request->url() === 'http://wa-gateway:3100/send'
                && ($request['target'] ?? null) === '6281234567890'
                && $request->hasHeader('X-Gateway-Secret', 'test-wa-secret');
        });
    }

    public function test_admin_can_view_mutasi_tab(): void
    {
        $this->seed();
        $admin = User::where('email', 'admin@rideon.my.id')->firstOrFail();

        $this->actingAs($admin)
            ->get('/finance?tab=mutasi')
            ->assertOk()
            ->assertSee('Endpoint Webhook Auto-Detect Mutasi');
    }
}
