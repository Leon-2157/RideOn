<?php

namespace Tests\Feature;

use App\Models\AiProvider;
use App\Models\AuditLog;
use App\Models\Driver;
use App\Models\DriverAttendanceLog;
use App\Models\DriverSchedule;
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
use App\Models\WalletTransaction;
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
        return User::where('email', 'admin@rideon.my.id')->firstOrFail();
    }

    public function test_unauthenticated_root_redirects_to_login_and_blocks_non_admin(): void
    {
        $this->seedAdmin();

        $this->get('/')->assertRedirect('/login');

        $customer = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'cust@rideon.my.id',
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
            'email' => 'admin@rideon.my.id',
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
            'email' => 'driver1@rideon.my.id',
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
            'ktp_number' => '1173010101990001',
            'sim_number' => '990111730001',
            'ktp_photo_url' => '/uploads/driver_ktp/ktp.jpg',
            'sim_photo_url' => '/uploads/driver_sim/sim.jpg',
            'stnk_photo_url' => '/uploads/driver_stnk/stnk.jpg',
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
            ->get('/registrations')
            ->assertStatus(200)
            ->assertSee('1173010101990001')
            ->assertSee('990111730001')
            ->assertSee('/uploads/driver_ktp/ktp.jpg')
            ->assertSee('/uploads/driver_sim/sim.jpg')
            ->assertSee('/uploads/driver_stnk/stnk.jpg');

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
            'email' => 'c1@rideon.my.id',
            'name' => 'Customer Satu',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);

        $drvUser = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'd1@rideon.my.id',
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
        $this->assertNull($promo->banner_url);

        \Illuminate\Support\Facades\Http::fake([
            '*/v1/upload' => \Illuminate\Support\Facades\Http::response([
                'url' => '/uploads/promo/test-banner.png',
                'full_url' => 'https://rideon.my.id/uploads/promo/test-banner.png',
            ], 201),
            '*/v1/promotions/*' => \Illuminate\Support\Facades\Http::response(['updated' => true], 200),
        ]);

        $bannerFile = \Illuminate\Http\UploadedFile::fake()->image('banner.png', 460, 200);
        $this->actingAs($admin)->post("/settings/promotions/{$promo->id}/banner", [
            'banner' => $bannerFile,
        ])->assertRedirect(route('admin.settings', ['tab' => 'promos']));
        $this->assertEquals('/uploads/promo/test-banner.png', $promo->fresh()->banner_url);

        $this->actingAs($admin)->get('/settings?tab=promos')
            ->assertStatus(200)
            ->assertSee('Banner Promo')
            ->assertSee('/uploads/promo/test-banner.png');

        $this->actingAs($admin)->post("/settings/promotions/{$promo->id}/banner", [
            'remove_banner' => 1,
        ])->assertRedirect(route('admin.settings', ['tab' => 'promos']));
        $this->assertNull($promo->fresh()->banner_url);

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
            'sender_contact' => 'user@rideon.my.id',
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

    public function test_marbun_owner_dashboard_attendance_reports_audit_logs_and_ticket_categories(): void
    {
        $admin = $this->seedAdmin();
        $owner = User::where('email', 'owner@rideon.my.id')->firstOrFail();

        // 1. Owner logs in and is redirected to Owner Dashboard; Admin is blocked (403)
        $this->post('/login', [
            'email' => 'owner@rideon.my.id',
            'password' => 'RideOnOwner2026!',
        ])->assertRedirect('/owner/dashboard');

        $this->actingAs($admin)->get('/owner/dashboard')->assertStatus(403);
        $this->actingAs($owner)->get('/owner/dashboard')->assertStatus(200)->assertSee('Dashboard Eksekutif Owner');

        // Seed a driver, wallet, and completed order
        $drvUser = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'kurir.marbun@rideon.my.id',
            'phone' => '+6285200011122',
            'name' => 'Kurir Marbun',
            'role' => 'DRIVER',
            'status' => 'ACTIVE',
        ]);
        $driver = Driver::create([
            'id' => (string) Str::uuid(),
            'user_id' => $drvUser->id,
            'vehicle_type' => 'MOTOR',
            'vehicle_brand' => 'Honda Beat',
            'vehicle_plate' => 'BL 9999 MB',
            'is_online' => true,
        ]);
        $wallet = Wallet::create([
            'id' => (string) Str::uuid(),
            'owner_type' => 'DRIVER',
            'owner_id' => $driver->id,
            'balance' => 10000,
            'updated_at' => now(),
        ]);
        $cust = User::create([
            'id' => (string) Str::uuid(),
            'email' => 'cust.marbun@rideon.my.id',
            'name' => 'Pelanggan Marbun',
            'role' => 'CUSTOMER',
            'status' => 'ACTIVE',
        ]);
        Order::create([
            'id' => (string) Str::uuid(),
            'order_code' => 'ORD-MRB-001',
            'service_type' => 'FLEX_SEND',
            'customer_id' => $cust->id,
            'driver_id' => $driver->id,
            'status' => 'COMPLETED',
            'payment_method' => 'CASH',
            'payment_status' => 'PAID',
            'pickup_address' => 'Toko Batuphat',
            'pickup_lat' => 5.2039,
            'pickup_lng' => 97.0642,
            'dropoff_address' => 'Muara Satu',
            'dropoff_lat' => 5.2050,
            'dropoff_lng' => 97.0650,
            'delivery_fee' => 10000,
            'talangan_actual_amount' => 50000,
            'platform_commission_driver' => 500,
            'total_customer_pay' => 60000,
        ]);

        // 2. Attendance schedule & manual attendance logging + Audit Log
        $this->actingAs($admin)->post('/attendance/schedules', [
            'driver_id' => $driver->id,
            'day_of_week' => 1,
            'shift_name' => 'Piket Pagi',
            'start_time' => '08:00',
            'end_time' => '17:00',
        ])->assertRedirect(route('admin.attendance'));
        $this->assertEquals(1, DriverSchedule::where('driver_id', $driver->id)->count());

        $this->actingAs($admin)->post('/attendance', [
            'driver_id' => $driver->id,
            'attendance_date' => now()->toDateString(),
            'online_time' => '08:05',
            'offline_time' => '17:05',
            'status' => 'HADIR',
            'notes' => 'Piket lengkap',
            'reason' => 'Rekap presensi shift pagi',
        ])->assertRedirect();
        $this->assertEquals(540, DriverAttendanceLog::where('driver_id', $driver->id)->value('duration_minutes'));
        $this->actingAs($admin)->get('/attendance')->assertStatus(200)->assertSee('Kurir Marbun');

        // 3. Periodic reports & CSV export
        $this->actingAs($admin)->get('/reports?period=monthly')->assertStatus(200)->assertSee('Kurir Marbun');
        $csvRes = $this->actingAs($admin)->get('/reports/export?period=monthly');
        $csvRes->assertStatus(200);
        $this->assertStringContainsString('Kurir Marbun', $csvRes->getContent());

        // 4. Owner-only manual wallet adjustment + wallet_transactions actor/approver + audit_logs
        $this->actingAs($admin)->post('/owner/wallets/adjust', [
            'driver_id' => $driver->id,
            'amount' => 5000,
            'reason' => 'Harus ditolak karena bukan Owner',
        ])->assertStatus(403);

        $this->actingAs($owner)->post('/owner/wallets/adjust', [
            'driver_id' => $driver->id,
            'amount' => 5000,
            'reason' => 'Rekonsiliasi selisih kas tunai',
        ])->assertRedirect(route('owner.dashboard'));

        $this->assertEquals(15000, $wallet->fresh()->balance);
        $wtx = WalletTransaction::where('wallet_id', $wallet->id)->where('tx_type', 'MANUAL_ADJUST')->firstOrFail();
        $this->assertEquals($owner->id, $wtx->actor_user_id);
        $this->assertEquals($owner->id, $wtx->approved_by);
        $this->assertTrue(AuditLog::where('action', 'MANUAL_WALLET_ADJUST')->exists());
        $this->actingAs($owner)->get('/audit-logs')->assertStatus(200)->assertSee('MANUAL_WALLET_ADJUST');

        // 5. Support ticket category filter
        SupportTicket::create([
            'id' => (string) Str::uuid(),
            'driver_id' => $driver->id,
            'channel' => 'WHATSAPP',
            'category' => 'SELISIH_BIAYA',
            'sender_contact' => '6285299990000',
            'subject' => 'Selisih nota belanja',
            'body' => 'Nominal talangan berbeda Rp 2.000',
            'status' => 'OPEN',
        ]);
        $this->actingAs($admin)
            ->get('/settings?tab=tickets&ticket_category=SELISIH_BIAYA')
            ->assertStatus(200)
            ->assertSee('SELISIH_BIAYA')
            ->assertSee('Selisih nota belanja');
    }
}
