<?php

return [

    'mailgun' => [
        'domain' => env('MAILGUN_DOMAIN'),
        'secret' => env('MAILGUN_SECRET'),
        'endpoint' => env('MAILGUN_ENDPOINT', 'api.mailgun.net'),
    ],

    'postmark' => [
        'token' => env('POSTMARK_TOKEN'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'rideon' => [
        'api_base_url' => rtrim(env('RIDEON_API_BASE_URL', env('NEXT_PUBLIC_API_BASE_URL', 'http://localhost:8088')), '/'),
        'internal_api_base_url' => rtrim(env('INTERNAL_API_BASE_URL', ''), '/'),
        'jwt_secret' => env('JWT_SECRET', 'change-this-to-at-least-32-random-characters-for-hs256'),
        'ai_encryption_key' => env('AI_ENCRYPTION_KEY', '0123456789abcdef0123456789abcdef'),
        'payg_secret' => env('PAYG_WEBHOOK_SECRET', 'rideon-payg-secret-2026'),
        'wa_base_url' => rtrim(env('WA_GATEWAY_URL', 'http://wa-gateway:3100'), '/'),
        'wa_secret' => env('WHATSAPP_GATEWAY_SECRET', 'rideon-wa-secret-2026'),
    ],

    'firebase' => [
        'project_id' => env('FIREBASE_PROJECT_ID', env('NEXT_PUBLIC_FIREBASE_PROJECT_ID', 'your-firebase-project-id')),
        'database_url' => rtrim(env('FIREBASE_DATABASE_URL', env('NEXT_PUBLIC_FIREBASE_DATABASE_URL', 'https://your-firebase-project-id-default-rtdb.asia-southeast1.firebasedatabase.app')), '/'),
        'api_key' => env('FIREBASE_API_KEY', env('NEXT_PUBLIC_FIREBASE_API_KEY', '')),
        'auth_domain' => env('FIREBASE_AUTH_DOMAIN', env('NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN', 'your-firebase-project-id.firebaseapp.com')),
    ],

];
