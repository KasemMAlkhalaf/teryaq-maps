<?php

namespace App\Services\Transit;

use App\Models\TransitDeparture;
use App\Models\TransitLine;
use App\Models\TransitStop;
use App\Models\TransitVehicle;
use App\Support\Geo;
use Carbon\CarbonImmutable;
use Illuminate\Support\Collection;

/**
 * Public-transport options from A to B: walk to a stop, ride, maybe change
 * once, walk to the destination.
 *
 * Small on purpose: a city has tens of lines, so trying every boarding /
 * alighting pair is cheap and easy to reason about. A real network would
 * move to RAPTOR or an OpenTripPlanner server.
 */
class TripPlanner
{
    /** How far people will walk to or from a stop, and between stops to change. */
    public const MAX_WALK_M = 1000;

    public const MAX_TRANSFER_WALK_M = 300;

    /** Beyond walking distance, intercity trips start/end with a taxi leg. */
    public const MAX_TAXI_ACCESS_M = 20000;

    private const WALK_M_PER_MIN = 75;

    /** Longest walk we'd suggest instead of riding. */
    private const MAX_WALK_INSTEAD_MIN = 40;

    /** Alternatives this much slower than the best aren't worth showing. */
    private const SLOWER_THAN_BEST_MIN = 20;

    /** Typical wait when no live vehicle is known (minutes). */
    private const DEFAULT_WAIT = [
        TransitLine::MICROBUS => 6,
        TransitLine::CITY_BUS => 10,
    ];

    /** Most rides in one trip (two changes) for the fallback search. */
    private const MAX_RIDES = 3;

    /** Per-request caches: the same walks and waits come up many times. */
    private array $accessCache = [];

    private array $waitCache = [];

    public function __construct(private LineProgress $progress) {}

    /** @return list<array<string, mixed>> best options first */
    public function plan(float $fromLat, float $fromLng, float $toLat, float $toLng, int $limit = 3): array
    {
        $this->accessCache = [];
        $this->waitCache = [];
        $lines = TransitLine::where('is_active', true)->with(['stops', 'departures'])->get();
        $live = TransitVehicle::live()->get()->groupBy('line_id');
        $from = ['lat' => $fromLat, 'lng' => $fromLng];
        $to = ['lat' => $toLat, 'lng' => $toLng];

        $options = collect();
        foreach ($lines as $line) {
            foreach ($this->rides($line, $from, $to, $live) as $ride) {
                $options->push($this->option([$ride['access'], $ride['leg'], $ride['egress']]));
            }
        }
        foreach ($this->transfers($lines, $from, $to, $live) as $legs) {
            $options->push($this->option($legs));
        }
        // Nothing within the city with at most one change: search rounds of
        // rides (up to two changes).
        $cityOptions = $options->filter(fn ($o) => collect($o['legs'])->where('type', 'ride')
            ->every(fn ($l) => $l['line']['type'] !== TransitLine::INTERCITY));
        if ($cityOptions->isEmpty() && ($legs = $this->rounds($lines, $from, $to, $live))) {
            $options->push($this->option($legs));
        }

        // On a short trip, riding has to beat walking the whole way; nobody
        // walks for an hour though, so long trips always get options.
        $walkAll = $this->walkLeg($from, $to, Geo::distance($fromLat, $fromLng, $toLat, $toLng))['minutes'];
        if ($walkAll <= self::MAX_WALK_INSTEAD_MIN) {
            $options = $options->filter(fn ($o) => $o['total_min'] < $walkAll);
        }
        $best = $options->min('total_min');

        // One option per sequence of lines, the fastest; skip ones far slower than the best.
        return $options
            ->filter(fn ($o) => $o['total_min'] <= $best + self::SLOWER_THAN_BEST_MIN)
            ->sortBy('total_min')
            ->unique(fn ($o) => collect($o['legs'])->where('type', 'ride')->pluck('line.id')->join('>'))
            ->take($limit)
            ->map(fn ($o) => $this->withPaths($o, $lines))
            ->values()
            ->all();
    }

    /** The street path of each ride in a chosen option. */
    private function withPaths(array $option, Collection $lines): array
    {
        $byId = $lines->keyBy('id');
        foreach ($option['legs'] as &$leg) {
            if ($leg['type'] === 'ride') {
                $line = $byId[$leg['line']['id']];
                $leg['path'] = $line->pathBetween(
                    $line->stops->firstWhere('id', $leg['board']['id']),
                    $line->stops->firstWhere('id', $leg['alight']['id']),
                );
            }
        }

        return $option;
    }

    /**
     * Ways to ride one line from near A to near B.
     *
     * @return list<array{access: array, leg: array, egress: array}>
     */
    private function rides(TransitLine $line, array $from, array $to, Collection $live): array
    {
        $stops = $line->stops->values();
        $intercity = $line->type === TransitLine::INTERCITY;
        $result = [];

        foreach ($stops as $i => $board) {
            $access = $this->access($from, $board, $intercity, 'to');
            if (! $access) {
                continue;
            }
            for ($j = $i + 1; $j < $stops->count(); $j++) {
                $egress = $this->access($stops[$j], $to, $intercity, 'from');
                if (! $egress) {
                    continue;
                }
                $leg = $this->rideLeg($line, $i, $j, $access['minutes'], $live);
                if ($leg) {
                    $result[] = ['access' => $access, 'leg' => $leg, 'egress' => $egress];
                }
            }
        }

        // Keep the quickest way on this line.
        usort($result, fn ($a, $b) => $this->minutes($a) <=> $this->minutes($b));

        return array_slice($result, 0, 1);
    }

    /** Two city lines with a change at the same (or a very close) stop. */
    private function transfers(Collection $lines, array $from, array $to, Collection $live): array
    {
        $city = $lines->where('type', '!=', TransitLine::INTERCITY);
        $found = [];

        foreach ($city as $first) {
            $s1 = $first->stops->values();
            foreach ($s1 as $i => $board) {
                $access = $this->access($from, $board, false, 'to');
                if (! $access) {
                    continue;
                }
                foreach ($city as $second) {
                    // Same line, or its way back (same number): riding past and
                    // returning is never a sensible change.
                    if ($second->id === $first->id
                        || ($first->code && $first->code === $second->code)
                        || $this->sameRoute($first, $second)) {
                        continue;
                    }
                    $s2 = $second->stops->values();
                    for ($a = $i + 1; $a < $s1->count(); $a++) {
                        foreach ($s2 as $k => $change) {
                            $gap = $this->distance($s1[$a], $change);
                            if ($gap > self::MAX_TRANSFER_WALK_M) {
                                continue;
                            }
                            for ($m = $k + 1; $m < $s2->count(); $m++) {
                                $egress = $this->access($s2[$m], $to, false, 'from');
                                if (! $egress) {
                                    continue;
                                }
                                $leg1 = $this->rideLeg($first, $i, $a, $access['minutes'], $live);
                                if (! $leg1) {
                                    continue;
                                }
                                $walk = $gap > 30 ? $this->walkLeg($s1[$a], $change, $gap) : null;
                                $reachChange = $access['minutes'] + $leg1['wait_min'] + $leg1['minutes'] + ($walk['minutes'] ?? 0);
                                $leg2 = $this->rideLeg($second, $k, $m, $reachChange, $live);
                                if (! $leg2) {
                                    continue;
                                }
                                $found[] = array_values(array_filter([$access, $leg1, $walk, $leg2, $egress]));
                            }
                        }
                    }
                }
            }
        }

        usort($found, fn ($x, $y) => $this->sumMinutes($x) <=> $this->sumMinutes($y));

        return array_slice($found, 0, 3);
    }

    /**
     * Round-based search (a small RAPTOR) over city lines: round k reaches
     * stops with k rides, changing lines on foot up to MAX_TRANSFER_WALK_M.
     * Returns the fastest way's legs, or null.
     */
    private function rounds(Collection $lines, array $from, array $to, Collection $live): ?array
    {
        $city = $lines->where('type', '!=', TransitLine::INTERCITY)->values();
        $stops = $city->flatMap(fn ($l) => $l->stops)->keyBy('id');

        // Round 0: stops we can walk to. label[stopId] = [minutes, legs]
        $label = [];
        foreach ($stops as $id => $stop) {
            if ($walk = $this->access($from, $stop, false, 'to')) {
                $label[$id] = [$walk['minutes'], [$walk]];
            }
        }
        $bestAt = array_map(fn ($l) => $l[0], $label);
        $best = null;

        for ($round = 1; $round <= self::MAX_RIDES && $label; $round++) {
            $next = [];
            foreach ($city as $line) {
                $seq = $line->stops->values();
                $boarded = null; // [tRef, index, arrive, legs]
                foreach ($seq as $j => $stop) {
                    if ($boarded) {
                        $arrive = $boarded[0] + $stop->pivot->minutes_from_start;
                        if ($arrive < ($bestAt[$stop->id] ?? INF) && $arrive < ($next[$stop->id][0] ?? INF)) {
                            $leg = $this->rideLeg($line, $boarded[1], $j, (int) round($boarded[2]), $live);
                            if ($leg) {
                                $next[$stop->id] = [$arrive, [...$boarded[3], $leg]];
                            }
                        }
                    }
                    if (isset($label[$stop->id]) && $j < $seq->count() - 1) {
                        $at = $label[$stop->id][0];
                        [$wait] = $this->wait($line, $stop->pivot->minutes_from_start, (int) round($at), $live);
                        if ($wait !== null) {
                            $tRef = $at + $wait - $stop->pivot->minutes_from_start;
                            if (! $boarded || $tRef < $boarded[0]) {
                                $boarded = [$tRef, $j, $at, $label[$stop->id][1]];
                            }
                        }
                    }
                }
            }

            // Change lines on foot between nearby stops.
            $walked = [];
            foreach ($next as $id => [$t, $legs]) {
                foreach ($stops as $id2 => $stop2) {
                    if ($id2 === $id) {
                        continue;
                    }
                    $gap = $this->distance($stops[$id], $stop2);
                    if ($gap > self::MAX_TRANSFER_WALK_M) {
                        continue;
                    }
                    $walk = $this->walkLeg($stops[$id], $stop2, $gap);
                    $t2 = $t + $walk['minutes'];
                    if ($t2 < ($next[$id2][0] ?? INF) && $t2 < ($walked[$id2][0] ?? INF)) {
                        $walked[$id2] = [$t2, [...$legs, $walk]];
                    }
                }
            }
            $next = $walked + $next;

            foreach ($next as $id => [$t, $legs]) {
                $bestAt[$id] = min($bestAt[$id] ?? INF, $t);
                if (end($legs)['type'] !== 'ride') {
                    continue; // finish from where the bus left us
                }
                if ($egress = $this->access($stops[$id], $to, false, 'from')) {
                    $total = $t + $egress['minutes'];
                    if (! $best || $total < $best[0]) {
                        $best = [$total, [...$legs, $egress]];
                    }
                }
            }
            $label = $next;
        }

        return $best[1] ?? null;
    }

    /** Walk (or, for intercity garages, a taxi) between a point and a stop. */
    private function access(array|TransitStop $a, array|TransitStop $b, bool $taxiAllowed, string $direction): ?array
    {
        $key = $this->key($a).'>'.$this->key($b).'|'.(int) $taxiAllowed;
        if (! array_key_exists($key, $this->accessCache)) {
            $this->accessCache[$key] = $this->computeAccess($a, $b, $taxiAllowed);
        }

        return $this->accessCache[$key];
    }

    private function key(array|TransitStop $p): string
    {
        return $p instanceof TransitStop ? 's'.$p->id : 'p'.$p['lat'].','.$p['lng'];
    }

    private function computeAccess(array|TransitStop $a, array|TransitStop $b, bool $taxiAllowed): ?array
    {
        $meters = $this->distance($a, $b);
        if ($meters <= self::MAX_WALK_M) {
            return $this->walkLeg($a, $b, $meters);
        }
        if ($taxiAllowed && $meters <= self::MAX_TAXI_ACCESS_M) {
            return [
                'type' => 'taxi',
                'from' => $this->point($a),
                'to' => $this->point($b),
                'distance_m' => (int) round($meters * 1.3),
                'minutes' => (int) ceil(Geo::cityEta($meters) / 60),
            ];
        }

        return null;
    }

    private function walkLeg(array|TransitStop $a, array|TransitStop $b, float $meters): array
    {
        $road = $meters * 1.25; // streets aren't straight lines

        return [
            'type' => 'walk',
            'from' => $this->point($a),
            'to' => $this->point($b),
            'distance_m' => (int) round($road),
            'minutes' => (int) max(1, ceil($road / self::WALK_M_PER_MIN)),
        ];
    }

    /**
     * Riding $line from stop index $i to $j, for someone reaching the
     * boarding stop $arriveIn minutes from now.
     */
    private function rideLeg(TransitLine $line, int $i, int $j, int $arriveIn, Collection $live): ?array
    {
        $stops = $line->stops->values();
        $board = $stops[$i];
        $alight = $stops[$j];
        $boardMin = $board->pivot->minutes_from_start;
        [$wait, $plate, $departs] = $this->wait($line, $boardMin, $arriveIn, $live);
        if ($wait === null) {
            return null;
        }

        return [
            'type' => 'ride',
            'line' => $line->summary(),
            'board' => $this->stop($board),
            'alight' => $this->stop($alight),
            'stops' => $j - $i,
            // Filled in for the final options only (see withPaths): slicing
            // street shapes for every candidate is the slow part.
            'path' => null,
            'minutes' => $alight->pivot->minutes_from_start - $boardMin,
            'wait_min' => $wait,
            'next_plate' => $plate,
            'departs_at' => $departs,
        ];
    }

    /**
     * Minutes to wait at the stop after getting there, using live vehicles
     * (city lines) or the timetable (intercity). Null when nothing runs.
     *
     * @return array{0: int|null, 1: string|null, 2: string|null}
     */
    private function wait(TransitLine $line, int $boardMin, int $arriveIn, Collection $live): array
    {
        return $this->waitCache["$line->id:$boardMin:$arriveIn"]
            ??= $this->computeWait($line, $boardMin, $arriveIn, $live);
    }

    private function computeWait(TransitLine $line, int $boardMin, int $arriveIn, Collection $live): array
    {
        if ($line->type === TransitLine::INTERCITY) {
            $now = CarbonImmutable::now();
            $next = $line->departures
                ->filter(fn (TransitDeparture $d) => $d->runsOn($now->dayOfWeek))
                ->map(fn (TransitDeparture $d) => $now->startOfDay()->setTimeFromTimeString($d->departs_at)->addMinutes($boardMin))
                ->filter(fn ($at) => $at->gte($now->addMinutes($arriveIn)))
                ->sort()
                ->first();
            if (! $next) {
                return [null, null, null]; // nothing left today
            }

            return [(int) round($now->diffInMinutes($next) - $arriveIn), null, $next->toIso8601String()];
        }

        $route = $line->stops->map(fn ($s) => ['lat' => $s->lat, 'lng' => $s->lng, 'minutes' => $s->pivot->minutes_from_start])->all();
        $best = null;
        foreach ($live[$line->id] ?? [] as $vehicle) {
            $p = $this->progress->progress($route, $vehicle->lat, $vehicle->lng);
            $eta = $p === null ? null : $this->progress->minutesTo($p, $boardMin);
            // A vehicle we can still catch.
            if ($eta !== null && $eta >= $arriveIn && ($best === null || $eta < $best[0])) {
                $best = [$eta, $vehicle->plate_number];
            }
        }
        if ($best) {
            return [$best[0] - $arriveIn, $best[1], null];
        }

        return [self::DEFAULT_WAIT[$line->type] ?? 10, null, null];
    }

    /** "A – B" and "B – A" are one route in two directions. */
    private function sameRoute(TransitLine $a, TransitLine $b): bool
    {
        $ends = fn (TransitLine $l) => collect(preg_split('/\s*–\s*/u', preg_replace('/^باص\s*(المطار:\s*)?/u', '', $l->name)))
            ->map(fn ($p) => trim($p))->sort()->join('|');

        return $ends($a) === $ends($b);
    }

    private function option(array $legs): array
    {
        $rides = collect($legs)->where('type', 'ride');

        return [
            'total_min' => $this->sumMinutes($legs),
            'walk_m' => collect($legs)->where('type', 'walk')->sum('distance_m'),
            'fare' => $rides->sum(fn ($l) => $l['line']['fare']),
            'transfers' => max(0, $rides->count() - 1),
            'legs' => array_values($legs),
        ];
    }

    private function sumMinutes(array $legs): int
    {
        return (int) collect($legs)->sum(fn ($l) => $l['minutes'] + ($l['wait_min'] ?? 0));
    }

    private function minutes(array $ride): int
    {
        return $this->sumMinutes([$ride['access'], $ride['leg'], $ride['egress']]);
    }

    private function distance(array|TransitStop $a, array|TransitStop $b): float
    {
        $a = $this->point($a);
        $b = $this->point($b);

        return Geo::distance($a['lat'], $a['lng'], $b['lat'], $b['lng']);
    }

    private function point(array|TransitStop $p): array
    {
        return $p instanceof TransitStop
            ? ['lat' => $p->lat, 'lng' => $p->lng, 'label' => $p->name]
            : ['lat' => $p['lat'], 'lng' => $p['lng'], 'label' => $p['label'] ?? null];
    }

    private function stop(TransitStop $s): array
    {
        return ['id' => $s->id, 'name' => $s->name, 'lat' => $s->lat, 'lng' => $s->lng];
    }
}
