<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (!Schema::hasTable('mutasis')) {
            Schema::create('mutasis', function (Blueprint $table) {
                $table->id();
                $table->string('order_id', 36)->nullable()->index();
                $table->string('qris_transaction_id', 36)->nullable()->index();
                $table->string('app_name', 50)->default('DANA'); // DANA, BCA, GOPAY, SHOPEEPAY, BRI, dll.
                $table->string('package_name', 100)->nullable(); // id.dana, com.bca, dll.
                $table->string('tipe', 10)->default('CR'); // CR (Masuk) / DB (Keluar)
                $table->decimal('nominal', 15, 2)->index();
                $table->string('sender', 150)->nullable();
                $table->string('title')->nullable();
                $table->text('content');
                $table->string('status', 30)->default('UNMATCHED'); // MATCHED, UNMATCHED, DUPLICATE, IGNORED
                $table->text('catatan')->nullable();
                $table->json('raw_payload')->nullable();
                $table->timestamps();
            });
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('mutasis');
    }
};
