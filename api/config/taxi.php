<?php

/*
| Teryaq Taxi settings.
|
| Fares are in Syrian pounds (new pound, after the 2026 redenomination).
| These are PLACEHOLDER numbers for development: set real ones (per city,
| per vehicle class) before launch.
*/

return [
    'fare' => [
        'currency' => 'ل.س',
        'base' => (int) env('TAXI_FARE_BASE', 50),
        'per_km' => (int) env('TAXI_FARE_PER_KM', 20),
        'per_minute' => (int) env('TAXI_FARE_PER_MINUTE', 3),
        'minimum' => (int) env('TAXI_FARE_MINIMUM', 100),
        // Fares are rounded up to this step so cash change is easy.
        'round_to' => 5,
    ],

    // Drivers only see requests whose pickup is within this distance.
    'dispatch_radius_m' => 5000,

    // A request nobody accepts within this many minutes is cancelled.
    'request_ttl_minutes' => 10,

    // A driver whose last location is older than this can't take requests.
    'driver_location_ttl_seconds' => 120,

    // Rough city speed for the driver's arrival estimate (km/h).
    'city_speed_kmh' => 25,

    // Road distance for quotes; falls back to straight line x 1.3.
    'osrm_url' => env('TAXI_OSRM_URL', 'https://routing.openstreetmap.de/routed-car'),
];
