<?php

return [
    'base_string' => env('QRIS_BASE_STRING', env('PAYG_STATIC_QRIS', '')),

    'merchant_name' => env('QRIS_MERCHANT_NAME', 'RideOn'),

    'nmid' => env('QRIS_NMID', ''),

    'acquirer' => env('QRIS_ACQUIRER', 'DANA Bisnis'),

    'expiry_minutes' => (int) env('QRIS_EXPIRY_MINUTES', env('QRIS_EXPIRE_MINUTES', 30)),
];
