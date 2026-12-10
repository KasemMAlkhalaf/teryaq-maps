<?php

namespace App\Support;

final class Geo
{
    /** Great-circle distance in meters. */
    public static function distance(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $r = 6371000;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2
            + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;

        return 2 * $r * asin(min(1, sqrt($a)));
    }

    /** Seconds for a car to cover a straight-line distance in the city. */
    public static function cityEta(float $meters): int
    {
        $roadMeters = $meters * 1.3;
        $speed = config('taxi.city_speed_kmh') / 3.6;

        return (int) max(60, round($roadMeters / $speed));
    }
}
