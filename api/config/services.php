<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Resend, Postmark, AWS, and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    // Teryaq Bank (separate service): Teryaq Taxi is a merchant there. The key and
    // webhook secret come from the bank's merchant settings; empty = cash only.
    'teryaq_bank' => [
        'url' => env('TERYAQ_BANK_URL', 'http://host.docker.internal:8200'),
        'api_key' => env('TERYAQ_BANK_API_KEY'),
        'webhook_secret' => env('TERYAQ_BANK_WEBHOOK_SECRET'),
        'timeout' => (int) env('TERYAQ_BANK_TIMEOUT', 8),
        // Fares are new pounds; the bank keeps old-pound minor units for now
        // (1 new pound = 100 old pounds = 10,000 minor units).
        'minor_per_fare_unit' => (int) env('TERYAQ_BANK_MINOR_PER_FARE_UNIT', 10000),
    ],

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

];
