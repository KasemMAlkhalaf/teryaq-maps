<?php

namespace Tests\Feature;

use App\Models\TransitLine;
use App\Models\TransitStop;
use App\Models\TransitVehicle;
use App\Services\Transit\LineProgress;
use App\Support\TransitDemo;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

class TransitTest extends TestCase
{
    use RefreshDatabase;

    private TransitLine $line;

    /** @var array<string, TransitStop> */
    private array $stops;

    protected function setUp(): void
    {
        parent::setUp();
        // A straight east-west line: A (0 min) -> B (10 min) -> C (20 min).
        $this->stops = [
            'A' => TransitStop::create(['name' => 'A', 'city' => 'دمشق', 'lat' => 33.50, 'lng' => 36.27]),
            'B' => TransitStop::create(['name' => 'B', 'city' => 'دمشق', 'lat' => 33.50, 'lng' => 36.29]),
            'C' => TransitStop::create(['name' => 'C', 'city' => 'دمشق', 'lat' => 33.50, 'lng' => 36.31]),
        ];
        $this->line = TransitLine::create([
            'name' => 'A – C', 'type' => TransitLine::MICROBUS, 'fare' => 50, 'color' => '#E65100',
        ]);
        foreach (['A' => 0, 'B' => 10, 'C' => 20] as $i => $minutes) {
            $this->line->lineStops()->create([
                'stop_id' => $this->stops[$i]->id,
                'position' => ord($i) - 64,
                'minutes_from_start' => $minutes,
            ]);
        }
    }

    public function test_progress_interpolates_between_stops(): void
    {
        $route = [
            ['lat' => 33.50, 'lng' => 36.27, 'minutes' => 0],
            ['lat' => 33.50, 'lng' => 36.29, 'minutes' => 10],
            ['lat' => 33.50, 'lng' => 36.31, 'minutes' => 20],
        ];
        $p = new LineProgress;

        // Halfway between A and B, slightly off the road.
        $this->assertEqualsWithDelta(5, $p->progress($route, 33.5005, 36.28), 0.01);
        $this->assertSame(15, $p->minutesTo(5, 20));
        $this->assertNull($p->minutesTo(15, 10), 'already passed B');
        $this->assertNull($p->progress($route, 33.60, 36.28), 'far off route');
    }

    public function test_stop_shows_live_arrivals_in_order(): void
    {
        $this->vehicle('near', 36.285);   // 2.5 min before B
        $this->vehicle('far', 36.272);    // ~9.5 min before B
        $this->vehicle('passed', 36.30);  // after B
        $this->vehicle('stale', 36.28, stale: true);

        $arrivals = $this->getJson("/api/transit/stops/{$this->stops['B']->id}")
            ->assertOk()
            ->assertJsonPath('stop.lines.0.type_label', 'سرفيس')
            ->json('arrivals');

        $this->assertSame(['near', 'far'], array_column($arrivals, 'plate'));
        $this->assertSame(3, $arrivals[0]['eta_min']);
    }

    public function test_nobody_boards_at_the_last_stop(): void
    {
        $this->vehicle('bus', 36.285);

        $this->getJson("/api/transit/stops/{$this->stops['C']->id}")
            ->assertOk()
            ->assertJsonCount(0, 'arrivals');
    }

    public function test_nearby_stops_are_sorted_by_distance(): void
    {
        $this->getJson('/api/transit/stops/nearby?lat=33.5&lng=36.288&radius=1500')
            ->assertOk()
            ->assertJsonPath('stops.0.name', 'B')
            ->assertJsonCount(1, 'stops');
    }

    public function test_line_returns_route_and_vehicles(): void
    {
        $this->vehicle('bus', 36.28);

        $this->getJson("/api/transit/lines/{$this->line->id}")
            ->assertOk()
            ->assertJsonCount(3, 'line.stops')
            ->assertJsonPath('line.stops.2.minutes', 20)
            ->assertJsonPath('line.vehicles.0.plate', 'bus');
    }

    public function test_intercity_trips_between_cities(): void
    {
        Carbon::setTestNow('2026-11-14 09:00:00');
        TransitDemo::seed();

        $trips = $this->getJson('/api/transit/trips?from=حمص&to=حلب&date=2026-11-14')
            ->assertOk()
            ->json('trips');

        // Damascus departures at 06:00 and 08:30 reach Homs at 08:00/10:30;
        // the 08:00 one has left already.
        $this->assertSame('2026-11-14T10:30:00+03:00', $trips[0]['departs_at']);
        $this->assertSame('2026-11-14T14:00:00+03:00', $trips[0]['arrives_at']);
        $this->assertSame(210, $trips[0]['duration_min']);
        $this->assertSame('كراج حمص', $trips[0]['from_stop']);

        $this->getJson('/api/transit/trips?from=حلب&to=حلب')->assertUnprocessable();
        $this->getJson('/api/transit/trips?from=دمشق&to=حلب&date=2026-11-01')
            ->assertJsonValidationErrors(['date' => 'اختر تاريخ اليوم أو بعده.']);
        $this->getJson('/api/transit/cities')->assertJsonFragment(['حلب']);
    }

    public function test_tracker_reports_location_with_its_code(): void
    {
        $vehicle = TransitVehicle::create([
            'line_id' => $this->line->id, 'plate_number' => 'دمشق 1', 'type' => TransitLine::MICROBUS,
        ]);
        $code = $vehicle->issueTrackerCode();

        $this->withHeader('X-Vehicle-Code', 'wrong')->getJson('/api/transit/tracker')->assertForbidden();

        // Codes work however the driver types them.
        $this->withHeader('X-Vehicle-Code', strtolower(str_replace('-', ' ', $code)))
            ->getJson('/api/transit/tracker')
            ->assertOk()
            ->assertJsonPath('vehicle.line.name', 'A – C');

        $this->withHeader('X-Vehicle-Code', $code)
            ->postJson('/api/transit/tracker/location', ['lat' => 33.50, 'lng' => 36.28, 'speed_kmh' => 30])
            ->assertOk();
        $this->assertTrue($vehicle->fresh()->isLive());

        // A new code disables the old phone.
        $vehicle->issueTrackerCode();
        $this->withHeader('X-Vehicle-Code', $code)->getJson('/api/transit/tracker')->assertForbidden();
    }

    public function test_demo_simulator_keeps_vehicles_live_and_clear_removes_it(): void
    {
        TransitDemo::seed();
        $this->assertSame(TransitVehicle::count(), TransitVehicle::live()->count());

        $this->travel(5)->minutes();
        $this->assertSame(0, TransitVehicle::live()->count());
        TransitDemo::tick(1);
        $this->assertSame(TransitVehicle::count(), TransitVehicle::live()->count());

        TransitDemo::clear();
        $this->assertSame(0, TransitVehicle::count());
        $this->assertSame(1, TransitLine::count(), 'only the test line is left');
        $this->assertSame(3, TransitStop::count());
    }

    private function vehicle(string $plate, float $lng, bool $stale = false): TransitVehicle
    {
        $vehicle = TransitVehicle::create([
            'line_id' => $this->line->id, 'plate_number' => $plate, 'type' => TransitLine::MICROBUS,
        ]);
        $vehicle->forceFill([
            'lat' => 33.50, 'lng' => $lng,
            'location_updated_at' => $stale ? now()->subMinutes(10) : now(),
        ])->save();

        return $vehicle;
    }
}
