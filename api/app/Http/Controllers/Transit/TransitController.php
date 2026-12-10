<?php

namespace App\Http\Controllers\Transit;

use App\Http\Controllers\Controller;
use App\Http\Controllers\Taxi\TaxiRules;
use App\Models\TransitDeparture;
use App\Models\TransitLine;
use App\Models\TransitStop;
use App\Models\TransitVehicle;
use App\Services\Transit\LineProgress;
use App\Services\Transit\TripPlanner;
use App\Support\Geo;
use Carbon\CarbonImmutable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Validation\ValidationException;

/** Public transport for riders: no account needed. */
class TransitController extends Controller
{
    public function __construct(private LineProgress $progress) {}

    /** Stops around a point, nearest first, with the lines that serve them. */
    public function nearby(Request $request): JsonResponse
    {
        $data = $request->validate(TaxiRules::point() + [
            'radius' => ['nullable', 'integer', 'between:100,5000'],
        ], TaxiRules::messages());
        $radius = $data['radius'] ?? 1000;
        $dLat = $radius / 111000;
        $dLng = $radius / (111000 * cos(deg2rad($data['lat'])));

        $stops = TransitStop::with(['lines' => fn ($q) => $q->where('is_active', true)])
            ->whereBetween('lat', [$data['lat'] - $dLat, $data['lat'] + $dLat])
            ->whereBetween('lng', [$data['lng'] - $dLng, $data['lng'] + $dLng])
            ->get()
            ->map(fn (TransitStop $s) => [
                ...$this->stopJson($s),
                'distance_m' => (int) round(Geo::distance($data['lat'], $data['lng'], $s->lat, $s->lng)),
                'lines' => $s->lines->map->summary()->values(),
            ])
            ->filter(fn ($s) => $s['distance_m'] <= $radius && count($s['lines']) > 0)
            ->sortBy('distance_m')
            ->take(30)
            ->values();

        return response()->json(['stops' => $stops]);
    }

    /** A stop with live arrivals (and today's departures for intercity lines). */
    public function stop(TransitStop $stop): JsonResponse
    {
        $lines = $stop->lines()->where('is_active', true)->with('stops')->get();
        $arrivals = collect();
        $departures = collect();

        foreach ($lines as $line) {
            $route = $this->route($line);
            $here = $line->stops->firstWhere('id', $stop->id);
            // Nobody boards at the last stop.
            if ($here->pivot->position === $line->stops->last()->pivot->position) {
                continue;
            }
            foreach ($line->vehicles()->live()->get() as $vehicle) {
                $progress = $this->progress->progress($route, $vehicle->lat, $vehicle->lng);
                $eta = $progress === null ? null : $this->progress->minutesTo($progress, $here->pivot->minutes_from_start);
                if ($eta !== null) {
                    $arrivals->push([
                        'line' => $line->summary(),
                        'plate' => $vehicle->plate_number,
                        'eta_min' => $eta,
                        'lat' => $vehicle->lat,
                        'lng' => $vehicle->lng,
                    ]);
                }
            }
            if ($line->type === TransitLine::INTERCITY) {
                $departures = $departures->merge($this->upcoming($line, $here->pivot->minutes_from_start, 4));
            }
        }

        return response()->json([
            'stop' => [
                ...$this->stopJson($stop),
                'lines' => $lines->map->summary()->values(),
            ],
            'arrivals' => $arrivals->sortBy('eta_min')->values(),
            'departures' => $departures->sortBy('departs_at')->values(),
        ]);
    }

    public function lines(Request $request): JsonResponse
    {
        $lines = TransitLine::where('is_active', true)
            ->when($request->query('type'), fn ($q, $type) => $q->where('type', $type))
            ->with('stops')
            ->withCount(['vehicles as live_vehicles' => fn ($q) => $q->live()])
            ->orderBy('type')->orderBy('name')
            ->get()
            ->map(fn (TransitLine $l) => [
                ...$l->summary(),
                'from' => $l->stops->first()?->name,
                'to' => $l->stops->last()?->name,
                'minutes' => $l->stops->last()?->pivot->minutes_from_start,
                'live_vehicles' => $l->live_vehicles,
            ]);

        return response()->json(['lines' => $lines]);
    }

    /** Route, stops and live vehicles; the app polls this to animate buses. */
    public function line(TransitLine $line): JsonResponse
    {
        abort_unless($line->is_active, 404);
        $line->load('stops');
        $route = $this->route($line);

        $vehicles = $line->vehicles()->live()->get()->map(fn (TransitVehicle $v) => [
            'plate' => $v->plate_number,
            'lat' => $v->lat,
            'lng' => $v->lng,
            'progress_min' => ($p = $this->progress->progress($route, $v->lat, $v->lng)) === null ? null : round($p, 1),
        ]);

        return response()->json(['line' => [
            ...$line->summary(),
            'stops' => $line->stops->map(fn (TransitStop $s) => [
                ...$this->stopJson($s),
                'minutes' => $s->pivot->minutes_from_start,
            ])->values(),
            'vehicles' => $vehicles->values(),
            'shape' => $line->shape,
            'verified' => $line->isVerified(),
            'departures' => $line->type === TransitLine::INTERCITY
                ? $line->departures->map(fn (TransitDeparture $d) => substr($d->departs_at, 0, 5))->values()
                : [],
        ]]);
    }

    /** Public-transport options from A to B, for the directions panel. */
    public function plan(Request $request, TripPlanner $planner): JsonResponse
    {
        $data = $request->validate([
            ...TaxiRules::point('from_'),
            ...TaxiRules::point('to_'),
        ], [
            '*.between' => 'الخدمة متاحة داخل سوريا فقط.',
            '*.required' => 'حدد نقطة الانطلاق والوجهة.',
        ]);

        return response()->json(['options' => $planner->plan(
            (float) $data['from_lat'], (float) $data['from_lng'],
            (float) $data['to_lat'], (float) $data['to_lng'],
        )]);
    }

    /** Cities reachable by intercity lines, for the search form. */
    public function cities(): JsonResponse
    {
        $cities = TransitStop::whereHas('lines', fn ($q) => $q
            ->where('type', TransitLine::INTERCITY)->where('is_active', true))
            ->distinct()->orderBy('city')->pluck('city');

        return response()->json(['cities' => $cities]);
    }

    /** Intercity trips from one city to another on a date. */
    public function trips(Request $request): JsonResponse
    {
        $data = $request->validate([
            'from' => ['required', 'string', 'max:60'],
            'to' => ['required', 'string', 'max:60', 'different:from'],
            'date' => ['nullable', 'date_format:Y-m-d'],
        ], [
            'from.required' => 'اختر مدينة الانطلاق.',
            'to.required' => 'اختر الوجهة.',
            'to.different' => 'الانطلاق والوجهة نفس المدينة.',
            'date.date_format' => 'التاريخ غير صحيح.',
        ]);
        $date = CarbonImmutable::parse($data['date'] ?? now()->toDateString())->startOfDay();
        if ($date->lt(now()->startOfDay())) {
            throw ValidationException::withMessages(['date' => 'اختر تاريخ اليوم أو بعده.']);
        }

        $trips = collect();
        $lines = TransitLine::where('type', TransitLine::INTERCITY)->where('is_active', true)
            ->with(['stops', 'departures'])->get();

        foreach ($lines as $line) {
            $from = $line->stops->first(fn ($s) => $s->city === $data['from']);
            $to = $line->stops->first(fn ($s) => $s->city === $data['to']
                && $from && $s->pivot->position > $from->pivot->position);
            if (! $from || ! $to) {
                continue;
            }
            foreach ($line->departures as $departure) {
                if (! $departure->runsOn($date->dayOfWeek)) {
                    continue;
                }
                $start = $date->setTimeFromTimeString($departure->departs_at);
                $leaves = $start->addMinutes($from->pivot->minutes_from_start);
                $arrives = $start->addMinutes($to->pivot->minutes_from_start);
                if ($leaves->lt(now())) {
                    continue;
                }
                $trips->push([
                    'line' => $line->summary(),
                    'from_stop' => $from->name,
                    'to_stop' => $to->name,
                    'departs_at' => $leaves->toIso8601String(),
                    'arrives_at' => $arrives->toIso8601String(),
                    'duration_min' => $to->pivot->minutes_from_start - $from->pivot->minutes_from_start,
                    'price' => $departure->price ?? $line->fare,
                    'seats' => $departure->seats,
                ]);
            }
        }

        return response()->json(['trips' => $trips->sortBy('departs_at')->values()]);
    }

    /** @return list<array{lat: float, lng: float, minutes: int}> */
    private function route(TransitLine $line): array
    {
        return $line->stops->map(fn (TransitStop $s) => [
            'lat' => $s->lat,
            'lng' => $s->lng,
            'minutes' => $s->pivot->minutes_from_start,
        ])->all();
    }

    private function upcoming(TransitLine $line, int $offset, int $limit): Collection
    {
        $today = CarbonImmutable::today();

        return $line->departures
            ->filter(fn (TransitDeparture $d) => $d->runsOn($today->dayOfWeek))
            ->map(fn (TransitDeparture $d) => $today->setTimeFromTimeString($d->departs_at)->addMinutes($offset))
            ->filter(fn ($at) => $at->gte(now()))
            ->take($limit)
            ->map(fn ($at) => ['line' => $line->summary(), 'departs_at' => $at->toIso8601String()])
            ->values();
    }

    private function stopJson(TransitStop $s): array
    {
        return ['id' => $s->id, 'name' => $s->name, 'city' => $s->city, 'lat' => $s->lat, 'lng' => $s->lng];
    }
}
