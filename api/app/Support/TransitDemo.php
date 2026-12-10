<?php

namespace App\Support;

use App\Models\TransitLine;
use App\Models\TransitStop;
use App\Models\TransitVehicle;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;

/**
 * Demo transit network (approximate stops and times, NOT real data) so the
 * app and admin panel have something to show before operators are on board.
 * Every demo line's operator ends with "(تجريبي)" and every demo vehicle's
 * plate starts with "تجريبي", which is how clear() finds them.
 */
final class TransitDemo
{
    public const TAG = '(تجريبي)';

    public const PLATE_PREFIX = 'تجريبي';

    /** name => [city, lat, lng] */
    private const STOPS = [
        'المزة جبل' => ['دمشق', 33.5072, 36.2395],
        'المزة أوتستراد' => ['دمشق', 33.5035, 36.2550],
        'ساحة الأمويين' => ['دمشق', 33.5132, 36.2771],
        'جسر الرئيس' => ['دمشق', 33.5122, 36.2904],
        'البرامكة' => ['دمشق', 33.5066, 36.2898],
        'المرجة' => ['دمشق', 33.5115, 36.2985],
        'شارع الثورة' => ['دمشق', 33.5180, 36.3005],
        'ساحة العباسيين' => ['دمشق', 33.5255, 36.3195],
        'ركن الدين' => ['دمشق', 33.5345, 36.2985],
        'جرمانا' => ['دمشق', 33.4880, 36.3460],
        'الطبالة' => ['دمشق', 33.4985, 36.3290],
        'باب مصلى' => ['دمشق', 33.4990, 36.3045],
        'كراج البولمان' => ['دمشق', 33.5410, 36.3330],
        'كراج حمص' => ['حمص', 34.7468, 36.7137],
        'كراج حماة' => ['حماة', 35.1350, 36.7480],
        'كراج حلب' => ['حلب', 36.1700, 37.1350],
        'كراج طرطوس' => ['طرطوس', 34.8890, 35.8866],
        'كراج اللاذقية' => ['اللاذقية', 35.5240, 35.7880],
    ];

    /** [name, code, type, operator, color, fare, [[stop, minutes], ...], vehicles, departures, two-way] */
    private const LINES = [
        ['مزة جبل – كراجات', '12', TransitLine::MICROBUS, 'سرافيس دمشق', '#E65100', 50,
            [['المزة جبل', 0], ['المزة أوتستراد', 6], ['ساحة الأمويين', 12], ['جسر الرئيس', 17],
                ['المرجة', 21], ['شارع الثورة', 25], ['ساحة العباسيين', 32], ['كراج البولمان', 40]], 3, [], true],
        ['جرمانا – البرامكة', '7', TransitLine::MICROBUS, 'سرافيس دمشق', '#6A1B9A', 40,
            [['جرمانا', 0], ['الطبالة', 8], ['باب مصلى', 16], ['البرامكة', 24]], 3, [], true],
        ['ركن الدين – البرامكة', 'B3', TransitLine::CITY_BUS, 'ترياق للنقل', '#0B7A6E', 30,
            [['ركن الدين', 0], ['شارع الثورة', 8], ['المرجة', 13], ['جسر الرئيس', 17], ['البرامكة', 21]], 2, [], true],
        ['دمشق – حمص – حماة – حلب', null, TransitLine::INTERCITY, 'ترياق للنقل', '#1565C0', 650,
            [['كراج البولمان', 0], ['كراج حمص', 120], ['كراج حماة', 170], ['كراج حلب', 330]], 1,
            [['06:00', 650], ['08:30', 650], ['11:00', 650], ['14:00', 650], ['17:30', 700], ['23:00', 700]], true],
        ['دمشق – حمص – طرطوس – اللاذقية', null, TransitLine::INTERCITY, 'الساحل للسفر', '#00838F', 600,
            [['كراج البولمان', 0], ['كراج حمص', 120], ['كراج طرطوس', 210], ['كراج اللاذقية', 270]], 1,
            [['07:00', 600], ['10:00', 600], ['15:00', 600], ['22:00', 650]], true],
    ];

    public static function seed(): string
    {
        self::clear();

        return DB::transaction(function () {
            $stops = [];
            foreach (self::STOPS as $name => [$city, $lat, $lng]) {
                $stops[$name] = TransitStop::firstOrCreate(['name' => $name, 'city' => $city], ['lat' => $lat, 'lng' => $lng]);
            }

            $plate = 100;
            $lines = 0;
            foreach (self::LINES as [$name, $code, $type, $operator, $color, $fare, $path, $vehicles, $departures, $twoWay]) {
                $directions = [[$name, $path]];
                if ($twoWay) {
                    $end = end($path)[1];
                    $back = array_map(fn ($p) => [$p[0], $end - $p[1]], array_reverse($path));
                    $parts = preg_split('/ – /u', $name);
                    $directions[] = [implode(' – ', array_reverse($parts)), $back];
                }
                foreach ($directions as [$lineName, $lineStops]) {
                    $line = TransitLine::create([
                        'name' => $lineName, 'code' => $code, 'type' => $type,
                        'operator' => "$operator ".self::TAG, 'color' => $color, 'fare' => $fare,
                    ]);
                    $lines++;
                    foreach ($lineStops as $i => [$stop, $minutes]) {
                        $line->lineStops()->create([
                            'stop_id' => $stops[$stop]->id, 'position' => $i + 1, 'minutes_from_start' => $minutes,
                        ]);
                    }
                    foreach ($departures as [$time, $price]) {
                        $line->departures()->create(['departs_at' => $time, 'price' => $price, 'seats' => 33]);
                    }
                    for ($v = 0; $v < $vehicles; $v++) {
                        TransitVehicle::create([
                            'line_id' => $line->id,
                            'plate_number' => self::PLATE_PREFIX.' '.$plate++,
                            'type' => $type,
                            'capacity' => match ($type) {
                                TransitLine::MICROBUS => 14, TransitLine::CITY_BUS => 40, default => 33,
                            },
                        ]);
                    }
                }
            }
            static::tick(0);

            return "$lines lines, ".count($stops).' stops, '.TransitVehicle::where('plate_number', 'like', self::PLATE_PREFIX.'%')->count().' vehicles';
        });
    }

    public static function clear(): void
    {
        DB::transaction(function () {
            TransitVehicle::where('plate_number', 'like', self::PLATE_PREFIX.'%')->delete();
            TransitLine::where('operator', 'like', '%'.self::TAG)->delete();
            TransitStop::whereIn('name', array_keys(self::STOPS))->doesntHave('lines')->delete();
        });
        Cache::forget('transit-demo-clock');
    }

    /**
     * Moves every demo vehicle along its line by $minutes of route time and
     * reports the new GPS points, as real trackers would.
     */
    public static function tick(float $minutes): int
    {
        $clock = Cache::get('transit-demo-clock', 0.0) + $minutes;
        Cache::forever('transit-demo-clock', $clock);

        $vehicles = TransitVehicle::with('line.stops')
            ->where('plate_number', 'like', self::PLATE_PREFIX.'%')
            ->get()
            ->groupBy('line_id');

        foreach ($vehicles as $group) {
            $line = $group->first()->line;
            $stops = $line?->stops;
            if (! $stops || $stops->count() < 2) {
                continue;
            }
            $total = $stops->last()->pivot->minutes_from_start;
            foreach ($group->values() as $i => $vehicle) {
                // Spread vehicles evenly along the line, then loop.
                $at = fmod($clock + $i * $total / $group->count(), $total);
                [$lat, $lng] = self::pointAt($line, $stops, $at);
                $vehicle->forceFill([
                    'lat' => $lat, 'lng' => $lng, 'speed_kmh' => 30, 'location_updated_at' => now(),
                ])->save();
            }
        }

        return $vehicles->flatten()->count();
    }

    /** GPS point $minutes into the line, between the two surrounding stops. */
    private static function pointAt(TransitLine $line, $stops, float $minutes): array
    {
        for ($i = 0; $i < $stops->count() - 1; $i++) {
            $a = $stops[$i];
            $b = $stops[$i + 1];
            $ma = $a->pivot->minutes_from_start;
            $mb = $b->pivot->minutes_from_start;
            if ($minutes <= $mb) {
                $t = $mb > $ma ? ($minutes - $ma) / ($mb - $ma) : 0;

                // Follow the streets between the two stops.
                return self::alongPath($line->pathBetween($a, $b), $t);
            }
        }

        return [$stops->last()->lat, $stops->last()->lng];
    }

    /** The point a fraction $t of the way along a polyline (by distance). */
    private static function alongPath(array $path, float $t): array
    {
        $lengths = [];
        $total = 0.0;
        for ($k = 1; $k < count($path); $k++) {
            $d = Geo::distance($path[$k - 1][0], $path[$k - 1][1], $path[$k][0], $path[$k][1]);
            $lengths[] = $d;
            $total += $d;
        }
        $goal = $t * $total;
        foreach ($lengths as $k => $d) {
            if ($goal <= $d && $d > 0) {
                $f = $goal / $d;

                return [
                    $path[$k][0] + $f * ($path[$k + 1][0] - $path[$k][0]),
                    $path[$k][1] + $f * ($path[$k + 1][1] - $path[$k][1]),
                ];
            }
            $goal -= $d;
        }

        return end($path);
    }
}
