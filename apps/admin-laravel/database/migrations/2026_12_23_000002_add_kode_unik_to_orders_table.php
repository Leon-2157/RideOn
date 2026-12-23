<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('orders') && !Schema::hasColumn('orders', 'kode_unik')) {
            Schema::table('orders', function (Blueprint $table) {
                $table->integer('kode_unik')->default(0)->comment('3-digit kode unik verifikasi mutasi QRIS otomatis');
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('orders') && Schema::hasColumn('orders', 'kode_unik')) {
            Schema::table('orders', function (Blueprint $table) {
                $table->dropColumn('kode_unik');
            });
        }
    }
};
