<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;

class DatabaseSeeder extends Seeder
{
    public function run(): void
    {
        $adminId = '00000000-0000-4000-8000-000000000001';
        if (!DB::table('users')->where('email', 'admin@rideon.my.id')->exists()) {
            DB::table('users')->insert([
                'id' => $adminId,
                'email' => 'admin@rideon.my.id',
                'phone' => '+628116700001',
                'password_hash' => Hash::make('RideOnAdmin2026!'),
                'name' => 'Super Admin RideOn',
                'role' => 'ADMIN',
                'status' => 'ACTIVE',
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        $ownerId = '00000000-0000-4000-8000-000000000002';
        if (!DB::table('users')->where('email', 'owner@rideon.my.id')->exists()) {
            DB::table('users')->insert([
                'id' => $ownerId,
                'email' => 'owner@rideon.my.id',
                'phone' => '+628116700002',
                'password_hash' => Hash::make('RideOnOwner2026!'),
                'name' => 'Reza Suhendri (Owner)',
                'role' => 'OWNER',
                'status' => 'ACTIVE',
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }

        $rules = [
            ['RIDE_MOTOR', 8000, 2.00, 2500, 8000, 0, 5.00, 5.00, 2000],
            ['RIDE_MOBIL', 15000, 2.00, 4000, 15000, 0, 5.00, 5.00, 3000],
            ['FLEX_FOOD', 6000, 2.00, 2000, 6000, 0, 5.00, 5.00, 2000],
            ['FLEX_SEND', 8000, 2.00, 2500, 8000, 3000, 5.00, 5.00, 2000],
        ];

        foreach ($rules as [$type, $base, $dist, $perKm, $min, $extra, $dPct, $sPct, $fee]) {
            if (!DB::table('pricing_rules')->where('service_type', $type)->exists()) {
                DB::table('pricing_rules')->insert([
                    'id' => (string) Str::uuid(),
                    'service_type' => $type,
                    'base_fare' => $base,
                    'base_distance_km' => $dist,
                    'per_km_fare' => $perKm,
                    'min_fare' => $min,
                    'extra_stop_fee' => $extra,
                    'driver_commission_pct' => $dPct,
                    'store_commission_pct' => $sPct,
                    'platform_fee_fixed' => $fee,
                    'is_active' => 1,
                    'updated_at' => now(),
                ]);
            }
        }
    }
}
