<?php

namespace App\Support;

use App\Models\TransitLine;
use App\Models\TransitStop;
use App\Models\TransitVehicle;
use Illuminate\Support\Facades\DB;
use RuntimeException;

/**
 * Loads a city network file (database/data/*.json, built by
 * database/data/build_damascus.py) into the transit tables.
 *
 * Re-running replaces what the previous import created (lines with a
 * source) and the demo city lines, but leaves lines staff added by hand
 * and intercity lines alone.
 */
final class TransitImport
{
    /** @return array{lines: int, stops: int, vehicles: int, approximate: int} */
    public static function fromFile(string $path, int $demoVehiclesPerLine = 0): array
    {
        if (! is_file($path)) {
            throw new RuntimeException("Missing $path");
        }
        $data = json_decode(file_get_contents($path), true, flags: JSON_THROW_ON_ERROR);

        return DB::transaction(function () use ($data, $demoVehiclesPerLine) {
            static::clear();

            $stops = [];
            foreach ($data['stops'] as $s) {
                $stop = TransitStop::firstOrNew(['name' => $s['name'], 'city' => $s['city']]);
                $stop->fill(['lat' => $s['lat'], 'lng' => $s['lng']])->save();
                $stops[$s['name']] = $stop;
            }

            $plate = 500;
            $vehicles = 0;
            foreach ($data['lines'] as $l) {
                $line = TransitLine::create([
                    'name' => $l['name'],
                    'type' => $l['type'],
                    'operator' => $l['operator'],
                    'color' => $l['color'],
                    'fare' => $l['fare'],
                    'shape' => $l['shape'],
                    'source' => $l['source'],
                ]);
                foreach ($l['stops'] as $i => $s) {
                    $line->lineStops()->create([
                        'stop_id' => $stops[$s['name']]->id,
                        'position' => $i + 1,
                        'minutes_from_start' => $s['minutes'],
                    ]);
                }
                for ($v = 0; $v < $demoVehiclesPerLine; $v++) {
                    TransitVehicle::create([
                        'line_id' => $line->id,
                        'plate_number' => TransitDemo::PLATE_PREFIX.' '.$plate++,
                        'type' => $line->type,
                        'capacity' => $line->type === TransitLine::MICROBUS ? 14 : 40,
                    ]);
                    $vehicles++;
                }
            }
            if ($vehicles) {
                TransitDemo::tick(0);
            }

            return [
                'lines' => count($data['lines']),
                'stops' => count($stops),
                'vehicles' => $vehicles,
                'approximate' => collect($data['lines'])->where('source', 'تقريبي')->count(),
            ];
        });
    }

    /** Removes imported lines, the demo city lines, and their demo vehicles. */
    public static function clear(): void
    {
        $lines = TransitLine::query()
            ->whereNotNull('source')
            ->orWhere(fn ($q) => $q->where('operator', 'like', '%'.TransitDemo::TAG)
                ->where('type', '!=', TransitLine::INTERCITY))
            ->pluck('id');

        TransitVehicle::whereIn('line_id', $lines)
            ->where('plate_number', 'like', TransitDemo::PLATE_PREFIX.'%')
            ->delete();
        TransitLine::whereIn('id', $lines)->delete();
        // Stops nothing uses any more.
        TransitStop::doesntHave('lines')->delete();
    }
}
