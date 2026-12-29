<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('users')) {
            Schema::create('users', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('email', 191)->nullable()->unique();
                $table->string('phone', 32)->nullable()->unique();
                $table->string('password_hash', 255)->nullable();
                $table->string('google_uid', 191)->nullable()->unique();
                $table->string('firebase_uid', 191)->nullable()->unique();
                $table->string('name', 191);
                $table->string('role', 32)->default('CUSTOMER');
                $table->string('status', 32)->default('ACTIVE');
                $table->string('avatar_url', 512)->nullable();
                $table->string('fcm_token', 512)->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('pricing_rules')) {
            Schema::create('pricing_rules', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('service_type', 32)->unique();
                $table->bigInteger('base_fare')->default(0);
                $table->decimal('base_distance_km', 5, 2)->default(2.00);
                $table->bigInteger('per_km_fare')->default(0);
                $table->bigInteger('min_fare')->default(0);
                $table->bigInteger('extra_stop_fee')->default(0);
                $table->decimal('driver_commission_pct', 5, 2)->default(5.00);
                $table->decimal('store_commission_pct', 5, 2)->default(5.00);
                $table->bigInteger('platform_fee_fixed')->default(0);
                $table->boolean('is_active')->default(true);
                $table->timestamp('updated_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('promotions')) {
            Schema::create('promotions', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('code', 64)->unique();
                $table->string('title', 191);
                $table->text('description')->nullable();
                $table->string('banner_url', 512)->nullable();
                $table->string('discount_type', 32)->default('FIXED');
                $table->bigInteger('discount_value')->default(0);
                $table->bigInteger('min_order_amount')->default(0);
                $table->bigInteger('max_discount_amount')->nullable();
                $table->integer('quota')->default(0);
                $table->integer('used_count')->default(0);
                $table->timestamp('start_at')->useCurrent();
                $table->timestamp('end_at')->nullable();
                $table->boolean('is_active')->default(true);
                $table->timestamp('created_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('ai_providers')) {
            Schema::create('ai_providers', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('display_name', 191);
                $table->string('adapter_type', 32)->default('openai_compatible');
                $table->string('base_url', 512);
                $table->text('api_key_encrypted');
                $table->string('model_name', 191);
                $table->text('system_prompt')->nullable();
                $table->decimal('temperature', 3, 2)->default(0.70);
                $table->integer('max_tokens')->default(1024);
                $table->integer('priority_order')->default(1);
                $table->boolean('is_active')->default(true);
                $table->timestamp('updated_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('system_settings')) {
            Schema::create('system_settings', function (Blueprint $table) {
                $table->string('key', 128)->primary();
                $table->text('value');
                $table->timestamp('updated_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('whatsapp_sessions')) {
            Schema::create('whatsapp_sessions', function (Blueprint $table) {
                $table->string('session_id', 191);
                $table->string('data_key', 191);
                $table->longText('data_value');
                $table->timestamp('updated_at')->useCurrent();
                $table->primary(['session_id', 'data_key']);
            });
        }

        if (!Schema::hasTable('drivers')) {
            Schema::create('drivers', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('user_id', 36)->unique();
                $table->string('vehicle_type', 16)->default('MOTOR');
                $table->string('vehicle_brand', 100);
                $table->string('vehicle_plate', 32)->unique();
                $table->string('ktp_number', 32)->nullable();
                $table->string('sim_number', 32)->nullable();
                $table->string('ktp_photo_url', 512)->nullable();
                $table->string('sim_photo_url', 512)->nullable();
                $table->string('stnk_photo_url', 512)->nullable();
                $table->boolean('is_online')->default(false);
                $table->bigInteger('cash_float_amount')->default(0);
                $table->decimal('last_lat', 10, 7)->nullable();
                $table->decimal('last_lng', 10, 7)->nullable();
                $table->decimal('rating_avg', 3, 2)->default(5.00);
                $table->integer('total_trips')->default(0);
                $table->string('approved_by', 36)->nullable();
                $table->timestamp('approved_at')->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('stores')) {
            Schema::create('stores', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('user_id', 36)->unique();
                $table->string('store_name', 191);
                $table->string('category', 100)->default('Kuliner');
                $table->text('description')->nullable();
                $table->text('address');
                $table->decimal('lat', 10, 7);
                $table->decimal('lng', 10, 7);
                $table->string('banner_url', 512)->nullable();
                $table->string('logo_url', 512)->nullable();
                $table->boolean('is_open')->default(true);
                $table->string('open_time', 16)->default('08:00');
                $table->string('close_time', 16)->default('22:00');
                $table->string('pin_hash', 255)->nullable();
                $table->decimal('rating_avg', 3, 2)->default(5.00);
                $table->string('approved_by', 36)->nullable();
                $table->timestamp('approved_at')->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('registrations')) {
            Schema::create('registrations', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('user_id', 36);
                $table->string('applicant_role', 32);
                $table->string('status', 32)->default('PENDING');
                $table->json('payload_json');
                $table->text('rejection_reason')->nullable();
                $table->string('reviewed_by', 36)->nullable();
                $table->timestamp('reviewed_at')->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('wallets')) {
            Schema::create('wallets', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('owner_type', 32);
                $table->string('owner_id', 36);
                $table->bigInteger('balance')->default(0);
                $table->string('bank_name', 100)->nullable();
                $table->string('bank_account_number', 64)->nullable();
                $table->string('bank_account_holder', 191)->nullable();
                $table->timestamp('updated_at')->useCurrent();
                $table->unique(['owner_type', 'owner_id']);
            });
        }

        if (!Schema::hasTable('store_menus')) {
            Schema::create('store_menus', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('store_id', 36);
                $table->string('name', 191);
                $table->text('description')->nullable();
                $table->string('category', 100)->default('Makanan');
                $table->bigInteger('price');
                $table->string('photo_url', 512)->nullable();
                $table->boolean('is_available')->default(true);
                $table->integer('stock')->default(100);
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('orders')) {
            Schema::create('orders', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('order_code', 32)->unique();
                $table->string('service_type', 32);
                $table->string('customer_id', 36);
                $table->string('driver_id', 36)->nullable();
                $table->string('store_id', 36)->nullable();
                $table->string('vehicle_type', 16)->default('MOTOR');
                $table->string('status', 32)->default('CREATED');
                $table->string('payment_method', 16)->default('CASH');
                $table->string('payment_status', 16)->default('UNPAID');
                $table->text('pickup_address');
                $table->decimal('pickup_lat', 10, 7);
                $table->decimal('pickup_lng', 10, 7);
                $table->text('dropoff_address');
                $table->decimal('dropoff_lat', 10, 7);
                $table->decimal('dropoff_lng', 10, 7);
                $table->decimal('distance_km', 8, 2)->default(0);
                $table->integer('duration_min')->default(0);
                $table->bigInteger('delivery_fee')->default(0);
                $table->bigInteger('items_subtotal')->default(0);
                $table->bigInteger('talangan_est_amount')->default(0);
                $table->bigInteger('talangan_actual_amount')->default(0);
                $table->bigInteger('parking_fee')->default(0);
                $table->bigInteger('discount_amount')->default(0);
                $table->bigInteger('platform_commission_driver')->default(0);
                $table->bigInteger('platform_commission_store')->default(0);
                $table->bigInteger('total_customer_pay')->default(0);
                $table->string('receipt_photo_url', 512)->nullable();
                $table->string('parking_photo_url', 512)->nullable();
                $table->text('notes')->nullable();
                $table->string('promo_code', 64)->nullable();
                $table->text('cancel_reason')->nullable();
                $table->timestamp('offer_expires_at')->nullable();
                $table->timestamp('accepted_at')->nullable();
                $table->timestamp('completed_at')->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('order_items')) {
            Schema::create('order_items', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('order_id', 36);
                $table->string('menu_id', 36)->nullable();
                $table->string('item_name', 191);
                $table->bigInteger('unit_price')->default(0);
                $table->integer('qty')->default(1);
                $table->bigInteger('subtotal')->default(0);
                $table->string('notes', 255)->nullable();
            });
        }

        if (!Schema::hasTable('withdrawals')) {
            Schema::create('withdrawals', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('wallet_id', 36);
                $table->string('requester_user_id', 36);
                $table->bigInteger('amount');
                $table->bigInteger('admin_fee')->default(0);
                $table->bigInteger('net_amount');
                $table->string('bank_name', 100);
                $table->string('bank_account_number', 64);
                $table->string('bank_account_holder', 191);
                $table->string('status', 32)->default('PENDING');
                $table->string('transfer_proof_url', 512)->nullable();
                $table->text('admin_notes')->nullable();
                $table->string('processed_by', 36)->nullable();
                $table->timestamp('processed_at')->nullable();
                $table->timestamp('created_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('qris_transactions')) {
            Schema::create('qris_transactions', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('reference_id', 64)->unique();
                $table->string('purpose', 32);
                $table->string('order_id', 36)->nullable();
                $table->string('user_id', 36);
                $table->bigInteger('base_amount')->nullable();
                $table->integer('unique_code')->nullable();
                $table->bigInteger('amount');
                $table->text('qris_payload');
                $table->string('status', 32)->default('PENDING');
                $table->timestamp('expires_at')->useCurrent();
                $table->timestamp('paid_at')->nullable();
                $table->string('verified_by', 36)->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('wallet_transactions')) {
            Schema::create('wallet_transactions', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('wallet_id', 36);
                $table->string('tx_type', 32);
                $table->bigInteger('amount');
                $table->bigInteger('balance_before');
                $table->bigInteger('balance_after');
                $table->string('reference_type', 64)->nullable();
                $table->string('reference_id', 64)->nullable();
                $table->string('description', 255);
                $table->string('actor_user_id', 36)->nullable();
                $table->string('approved_by', 36)->nullable();
                $table->timestamp('created_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('talangan_claims')) {
            Schema::create('talangan_claims', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('order_id', 36)->unique();
                $table->string('driver_id', 36);
                $table->bigInteger('claimed_amount');
                $table->string('goods_photo_url', 512);
                $table->string('receipt_photo_url', 512);
                $table->string('status', 32)->default('SUBMITTED_STEP1');
                $table->string('orphanage_name', 191)->nullable();
                $table->string('donation_photo_url', 512)->nullable();
                $table->text('admin_notes')->nullable();
                $table->string('reviewed_by', 36)->nullable();
                $table->timestamp('step1_approved_at')->nullable();
                $table->timestamp('reimbursed_at')->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('support_tickets')) {
            Schema::create('support_tickets', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('user_id', 36)->nullable();
                $table->string('order_id', 36)->nullable();
                $table->string('driver_id', 36)->nullable();
                $table->string('channel', 32)->default('IN_APP');
                $table->string('category', 64)->default('LAINNYA');
                $table->string('sender_contact', 191);
                $table->string('subject', 255);
                $table->text('body');
                $table->string('status', 32)->default('OPEN');
                $table->text('admin_reply')->nullable();
                $table->string('replied_by', 36)->nullable();
                $table->timestamp('replied_at')->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('user_addresses')) {
            Schema::create('user_addresses', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('user_id', 36);
                $table->string('label', 64)->default('Rumah');
                $table->text('address');
                $table->decimal('lat', 10, 7);
                $table->decimal('lng', 10, 7);
                $table->string('note', 255)->nullable();
                $table->boolean('is_primary')->default(false);
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('order_messages')) {
            Schema::create('order_messages', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('order_id', 36);
                $table->string('sender_user_id', 36);
                $table->string('sender_role', 32)->default('CUSTOMER');
                $table->string('sender_name', 191);
                $table->text('message_text');
                $table->timestamp('created_at')->useCurrent();
            });
        }

        if (!Schema::hasTable('driver_schedules')) {
            Schema::create('driver_schedules', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('driver_id', 36);
                $table->unsignedTinyInteger('day_of_week');
                $table->string('shift_name', 64)->default('Reguler');
                $table->string('start_time', 8)->default('08:00');
                $table->string('end_time', 8)->default('21:00');
                $table->boolean('is_active')->default(true);
                $table->timestamps();
                $table->unique(['driver_id', 'day_of_week']);
            });
        }

        if (!Schema::hasTable('driver_attendance_logs')) {
            Schema::create('driver_attendance_logs', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('driver_id', 36);
                $table->date('attendance_date');
                $table->timestamp('online_at')->useCurrent();
                $table->timestamp('offline_at')->nullable();
                $table->integer('duration_minutes')->default(0);
                $table->string('status', 32)->default('HADIR');
                $table->string('notes', 255)->nullable();
                $table->string('recorded_by', 36)->nullable();
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('audit_logs')) {
            Schema::create('audit_logs', function (Blueprint $table) {
                $table->string('id', 36)->primary();
                $table->string('actor_user_id', 36)->nullable();
                $table->string('actor_role', 32);
                $table->string('actor_name', 191);
                $table->string('action', 64);
                $table->string('entity_type', 64);
                $table->string('entity_id', 64);
                $table->text('before_json')->nullable();
                $table->text('after_json')->nullable();
                $table->text('reason')->nullable();
                $table->string('evidence_url', 512)->nullable();
                $table->timestamp('created_at')->useCurrent();
            });
        }
    }

    public function down(): void
    {
        foreach ([
            'audit_logs',
            'driver_attendance_logs',
            'driver_schedules',
            'order_messages',
            'user_addresses',
            'support_tickets',
            'talangan_claims',
            'wallet_transactions',
            'qris_transactions',
            'withdrawals',
            'order_items',
            'orders',
            'store_menus',
            'wallets',
            'registrations',
            'stores',
            'drivers',
            'whatsapp_sessions',
            'system_settings',
            'ai_providers',
            'promotions',
            'pricing_rules',
            'users',
        ] as $table) {
            Schema::dropIfExists($table);
        }
    }
};
