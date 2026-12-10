<?php

namespace App\Services\Transit;

/**
 * Where a vehicle is along its line, in "minutes from the first stop".
 *
 * The line is the polyline through its stops; each stop carries its usual
 * travel time from the start. The vehicle's GPS point is projected onto the
 * nearest segment and the minutes are interpolated, so the time to any stop
 * is simply stopMinutes - progress.
 */
class LineProgress
{
    /** A vehicle farther than this from its route is off-route (detour, depot). */
    public const MAX_OFF_ROUTE_M = 600;

    /**
     * @param  list<array{lat: float, lng: float, minutes: int}>  $stops  in travel order
     */
    public function progress(array $stops, float $lat, float $lng): ?float
    {
        if (count($stops) < 2) {
            return null;
        }
        $cos = cos(deg2rad($lat));
        // Local flat projection in meters; plenty accurate within a city.
        $xy = fn (float $la, float $lo) => [$lo * 111320 * $cos, $la * 110540];
        [$px, $py] = $xy($lat, $lng);

        $best = null;
        $bestDistance = INF;
        for ($i = 0; $i < count($stops) - 1; $i++) {
            [$ax, $ay] = $xy($stops[$i]['lat'], $stops[$i]['lng']);
            [$bx, $by] = $xy($stops[$i + 1]['lat'], $stops[$i + 1]['lng']);
            $dx = $bx - $ax;
            $dy = $by - $ay;
            $lengthSq = $dx * $dx + $dy * $dy;
            $t = $lengthSq > 0 ? max(0, min(1, (($px - $ax) * $dx + ($py - $ay) * $dy) / $lengthSq)) : 0;
            $distance = hypot($px - ($ax + $t * $dx), $py - ($ay + $t * $dy));
            if ($distance < $bestDistance) {
                $bestDistance = $distance;
                $best = $stops[$i]['minutes'] + $t * ($stops[$i + 1]['minutes'] - $stops[$i]['minutes']);
            }
        }

        return $bestDistance <= self::MAX_OFF_ROUTE_M ? $best : null;
    }

    /** Minutes until the vehicle reaches a stop, or null if it already passed it. */
    public function minutesTo(float $progress, int $stopMinutes): ?int
    {
        $left = $stopMinutes - $progress;
        if ($left < -0.5) {
            return null;
        }

        return (int) max(0, round($left));
    }
}
