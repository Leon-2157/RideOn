<?php

return [
    // Secret key untuk verifikasi keaslian webhook dari HP Android (MacroDroid)
    'webhook_secret' => env('MUTASI_WEBHOOK_SECRET', env('PAYG_WEBHOOK_SECRET', '')),

    // Aktifkan kode unik 3-digit (100-999) pada saat checkout QRIS
    'enable_kode_unik' => (bool) env('MUTASI_ENABLE_KODE_UNIK', true),

    // Batas waktu toleransi pencocokan order (dalam menit)
    'match_window_minutes' => (int) env('MUTASI_MATCH_WINDOW_MINUTES', 1440), // 24 jam

    // Kirim notifikasi WhatsApp otomatis saat mutasi cocok & lunas
    'send_wa_notification' => (bool) env('MUTASI_SEND_WA_NOTIFICATION', false),

    // Nomor WhatsApp penerima notifikasi pembayaran (format 628...)
    'notify_phone' => env('PAYMENT_NOTIFY_PHONE', ''),
];
