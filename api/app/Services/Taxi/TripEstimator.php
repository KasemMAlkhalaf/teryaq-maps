<?php

namespace App\Services\Taxi;

use App\Models\Setting;
use App\Support\Geo;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * Road distance, time and expected fare for a trip. The server computes this
 * itself so the app can't send its own (cheaper) numbers.
 */
class TripEstimator
{
    /** @return array{distance_m: int, duration_s: int, fare: int, currency: string} */
    public function estimate(float $fromLat, float $fromLng, float $toLat, float $toLng): array
    {
        [$meters, $seconds] = $this->route($fromLat, $fromLng, $toLat, $toLng);

        return [
            'distance_m' => $meters,
            'duration_s' => $seconds,
            'fare' => $this->fare($meters, $seconds),
            'currency' => config('taxi.fare.currency'),
        ];
    }

    public function fare(int $meters, int $seconds): int
    {
        $f = Setting::fare();
        $raw = $f['base'] + $f['per_km'] * $meters / 1000 + $f['per_minute'] * $seconds / 60;
        $step = max(1, $f['round_to']);

        return (int) max($f['minimum'], ceil($raw / $step) * $step);
    }

    /** @return array{0: int, 1: int} meters, seconds */
    private function route(float $fromLat, float $fromLng, float $toLat, float $toLng): array
    {
        try {
            $response = Http::timeout(5)
                ->withUserAgent('Teryaq/1.0')
                ->get(sprintf(
                    '%s/route/v1/driving/%F,%F;%F,%F',
                    rtrim(config('taxi.osrm_url'), '/'),
                    $fromLng, $fromLat, $toLng, $toLat,
                ), ['overview' => 'false']);

            $route = $response->json('routes.0');
            if ($response->successful() && $route) {
                return [(int) round($route['distance']), (int) round($route['duration'])];
            }
        } catch (Throwable) {
            // Fall through to the straight-line estimate.
        }

        $straight = Geo::distance($fromLat, $fromLng, $toLat, $toLng);

        return [(int) round($straight * 1.3), Geo::cityEta($straight)];
    }
}
