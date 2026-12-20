<?php

namespace Tests\Feature;

use App\Models\AiProvider;
use App\Models\Driver;
use App\Models\Order;
use App\Models\PricingRule;
use App\Models\Promotion;
use App\Models\QrisTransaction;
use App\Models\Registration;
use App\Models\Store;
use App\Models\SupportTicket;
use App\Models\TalanganClaim;
use App\Models\User;
use App\Models\Wallet;
use App\Models\Withdrawal;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;
use Tests\TestCase;

class AdminDashboardTest extends TestCase
{
    use RefreshDatabase;

    private function seedAdmin(): User
    {
        $this->seed();
        return User::where('email', 'admin@rideons.app')->firstOrFail();
    }

    public function test_unauthenticated_root_redirects_to_login_and_blocks_non_admin(): void
    {
        $this->seedAdmin();

        $this->get('/')->assertRedirect('/login');

        $customer = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'cust@rideons.app',
            'phone' => '+628123456789',
            'password_hash' => Hash::make('CustPass123!'),
            'name' => 'Cut Putri',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);

        $this->post('/login', [
            'email' => $customer->email,
            'password' => 'CustPass123!',
        ])->assertSessionHasErrors('email');

        $this->assertGuest();
    }

    public function test_admin_can_login_and_view_overview_map_and_directories(): void
    {
        $admin = $this->seedAdmin();

        $this->post('/login', [
            'email' => 'admin@rideons.app',
            'password' => 'RideOnAdmin2026!',
        ])->assertRedirect('/overview');

        $this->assertAuthenticatedAs($admin);

        $this->get('/overview')->assertStatus(200)->assertSee('Ringkasan Eksekutif');
        $this->post('/overview/ai-summary')->assertRedirect('/overview');

        $this->get('/map')->assertStatus(200)->assertSee((string) config('services.firebase.project_id'));
        $this->get('/map/locations.json')->assertStatus(200)->assertJsonStructure(['points', 'timestamp']);

        $this->get('/orders')->assertStatus(200);
        $this->get('/drivers')->assertStatus(200);
        $this->get('/stores')->assertStatus(200);
        $this->get('/customers')->assertStatus(200);
    }

    public function test_registration_approval_activates_driver_and_creates_wallet(): void
    {
        $admin = $this->seedAdmin();

        $driverUser = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'driver1@rideons.app',
            'phone' => '+628119998887',
            'password_hash' => Hash::make('Driver123!'),
            'name' => 'Teuku Hendra',
            'role' => 'DRIVER',
            'status' => 'PENDING_APPROVAL',
        ]);

        $driver = Driver::create([
            'id' => (string) Str::uuid(),
            'user_id' => $driverUser->id,
            'vehicle_type' => 'MOTOR',
            'vehicle_brand' => 'Honda Vario 160',
            'vehicle_plate' => 'BL 4567 LN',
            'is_online' => false,
        ]);

        $reg = Registration::create([
            'id' => (string) Str::uuid(),
            'user_id' => $driverUser->id,
            'applicant_role' => 'DRIVER',
            'status' => 'PENDING',
            'payload_json' => ['vehicle_plate' => 'BL 4567 LN', 'vehicle_type' => 'MOTOR'],
        ]);

        $this->actingAs($admin)
            ->post("/registrations/{$reg->id}/decide", ['action' => 'approve'])
            ->assertSessionHas('status');

        $this->assertEquals('APPROVED', $reg->fresh()->status);
        $this->assertEquals('ACTIVE', $driverUser->fresh()->status);
        $this->assertTrue($driver->fresh()->is_online);
        $this->assertEquals(0, Wallet::where('owner_type', 'DRIVER')->where('owner_id', $driver->id)->value('balance'));
    }

    public function test_finance_qris_confirm_withdrawal_refund_and_talangan_reimburse(): void
    {
        $admin = $this->seedAdmin();

        $cust = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'c1@rideons.app',
            'name' => 'Customer Satu',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);

        $drvUser = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'd1@rideons.app',
            'name' => 'Driver Satu',
            'role' => 'DRIVER',
            'status' => 'ACTIVE',
        ]);

        $driver = Driver::create([
            'id' => (string) Str::uuid(),
            'user_id' => $drvUser->id,
            'vehicle_type' => 'MOTOR',
            'vehicle_brand' => 'Yamaha NMAX',
            'vehicle_plate' => 'BL 1111 AA',
            'is_online' => true,
        ]);

        $wallet = Wallet::create([
            'id' => (string) Str::uuid(),
            'owner_type' => 'DRIVER',
            'owner_id' => $driver->id,
            'balance' => 50000,
            'updated_at' => now(),
        ]);

        $order = Order::create([
            'id' => (string) Str::uuid(),
            'order_code' => 'ORD-TEST-001',
            'service_type' => 'FLEX_FOOD',
            'customer_id' => $cust->id,
            'status' => 'CREATED',
            'payment_method' => 'QRIS',
            'payment_status' => 'PENDING',
            'pickup_address' => 'Blang Pulo',
            'pickup_lat' => 5.2041,
            'pickup_lng' => 97.0638,
            'dropoff_address' => 'Bukit Indah',
            'dropoff_lat' => 5.2015,
            'dropoff_lng' => 97.0619,
            'total_customer_pay' => 32000,
        ]);

        $qris = QrisTransaction::create([
            'id' => (string) Str::uuid(),
            'reference_id' => 'PAYG-LARAVEL-01',
            'purpose' => 'ORDER_PAYMENT',
            'order_id' => $order->id,
            'user_id' => $cust->id,
            'base_amount' => 32000,
            'unique_code' => 114,
            'amount' => 32114,
            'qris_payload' => '000201010212',
            'status' => 'PENDING',
            'expires_at' => now()->addMinutes(15),
        ]);

        $this->actingAs($admin)
            ->post("/finance/qris/{$qris->reference_id}/confirm")
            ->assertRedirect(route('admin.finance', ['tab' => 'qris']));

        $this->assertEquals('PAID', $qris->fresh()->status);
        $this->assertEquals('WAITING_STORE_CONFIRM', $order->fresh()->status);

        $withdrawal = Withdrawal::create([
            'id' => (string) Str::uuid(),
            'wallet_id' => $wallet->id,
            'requester_user_id' => $drvUser->id,
            'amount' => 25000,
            'admin_fee' => 2000,
            'net_amount' => 23000,
            'bank_name' => 'BSI',
            'bank_account_number' => '7001234567',
            'bank_account_holder' => 'Driver Satu',
            'status' => 'PENDING',
            'created_at' => now(),
        ]);

        $this->actingAs($admin)
            ->post("/finance/withdrawals/{$withdrawal->id}/decide", [
                'action' => 'reject',
                'admin_notes' => 'Nomor rekening salah',
            ])
            ->assertRedirect(route('admin.finance', ['tab' => 'withdrawals']));

        $this->assertEquals('REJECTED', $withdrawal->fresh()->status);
        $this->assertEquals(75000, $wallet->fresh()->balance);

        $claim = TalanganClaim::create([
            'id' => (string) Str::uuid(),
            'order_id' => $order->id,
            'driver_id' => $driver->id,
            'claimed_amount' => 40000,
            'goods_photo_url' => '/uploads/goods.png',
            'receipt_photo_url' => '/uploads/receipt.png',
            'status' => 'SUBMITTED_STEP1',
        ]);

        $this->actingAs($admin)->post("/finance/talangan/{$claim->id}/decide", ['action' => 'approve-step1']);
        $this->assertEquals('APPROVED_FOR_DONATION', $claim->fresh()->status);

        $this->actingAs($admin)->post("/finance/talangan/{$claim->id}/decide", ['action' => 'reimburse']);
        $this->assertEquals('COMPLETED_REIMBURSED', $claim->fresh()->status);
        $this->assertEquals(115000, $wallet->fresh()->balance);
    }

    public function test_settings_tariffs_promos_encrypted_ai_providers_and_tickets(): void
    {
        $admin = $this->seedAdmin();
        $flexSendRule = PricingRule::where('service_type', 'FLEX_SEND')->firstOrFail();

        $this->actingAs($admin)->put("/settings/pricing-rules/{$flexSendRule->id}", [
            'base_fare' => 9000,
            'base_distance_km' => 2.5,
            'per_km_fare' => 2500,
            'min_fare' => 9000,
            'extra_stop_fee' => 3500,
            'platform_fee_fixed' => 2000,
            'driver_commission_pct' => 5,
            'store_commission_pct' => 5,
        ])->assertRedirect(route('admin.settings', ['tab' => 'tariffs']));

        $this->assertEquals(3500, $flexSendRule->fresh()->extra_stop_fee);
        $this->assertEquals(2.5, $flexSendRule->fresh()->base_distance_km);

        $this->actingAs($admin)->post('/settings/promotions', [
            'code' => 'unimal2026',
            'title' => 'Promo Mahasiswa Unimal',
            'description' => 'Potongan Rp 4000',
            'discount_type' => 'FIXED',
            'discount_value' => 4000,
            'min_order_amount' => 15000,
            'quota' => 50,
        ])->assertRedirect(route('admin.settings', ['tab' => 'promos']));

        $promo = Promotion::where('code', 'UNIMAL2026')->firstOrFail();
        $this->actingAs($admin)->post("/settings/promotions/{$promo->id}/toggle");
        $this->assertFalse($promo->fresh()->is_active);
        $this->actingAs($admin)->delete("/settings/promotions/{$promo->id}");
        $this->assertNull(Promotion::find($promo->id));

        $rawSecret = 'AIzaSySecretKeyForUnitTest998877';
        $this->actingAs($admin)->post('/settings/ai-providers', [
            'display_name' => 'Gemini Primary',
            'adapter_type' => 'gemini_native',
            'base_url' => 'https://generativelanguage.googleapis.com/v1beta',
            'model_name' => 'gemini-2.5-flash',
            'api_key' => $rawSecret,
            'priority_order' => 1,
        ])->assertRedirect(route('admin.settings', ['tab' => 'ai']));

        $provider = AiProvider::firstOrFail();
        $this->assertNotEquals($rawSecret, $provider->api_key_encrypted);

        $this->actingAs($admin)
            ->get('/settings?tab=ai')
            ->assertStatus(200)
            ->assertDontSee($rawSecret)
            ->assertSee('AIza****8877');

        $this->actingAs($admin)->delete("/settings/ai-providers/{$provider->id}");
        $this->assertEquals(0, AiProvider::count());

        $ticket = SupportTicket::create([
            'id' => (string) Str::uuid(),
            'channel' => 'IN_APP',
            'sender_contact' => 'user@rideons.app',
            'subject' => 'Kendala Topup',
            'body' => 'Mohon cek QRIS saya',
            'status' => 'OPEN',
        ]);

        $this->actingAs($admin)->post("/settings/support-tickets/{$ticket->id}/reply", [
            'reply' => 'Sudah kami verifikasi lunas ya kak.',
            'status' => 'RESOLVED',
        ])->assertRedirect(route('admin.settings', ['tab' => 'tickets']));

        $this->assertEquals('RESOLVED', $ticket->fresh()->status);
        $this->assertEquals('Sudah kami verifikasi lunas ya kak.', $ticket->fresh()->admin_reply);
    }
}
