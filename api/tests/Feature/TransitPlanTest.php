<?php

namespace Tests\Feature;

use App\Models\TransitVehicle;
use App\Support\TransitDemo;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

/** Trip planning on the demo network (see App\Support\TransitDemo). */
class TransitPlanTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Carbon::setTestNow('2026-11-14 09:00:00');
        TransitDemo::seed();
        // No live vehicles: waits fall back to typical headways, so results are stable.
        TransitVehicle::query()->update(['location_updated_at' => null]);
    }

    private function plan(float $fromLat, float $fromLng, float $toLat, float $toLng): array
    {
        return $this->getJson("/api/transit/plan?from_lat=$fromLat&from_lng=$fromLng&to_lat=$toLat&to_lng=$toLng")
            ->assertOk()
            ->json('options');
    }

    public function test_direct_line_with_walks_at_both_ends(): void
    {
        // Near المزة جبل -> near المرجة: line 12 directly.
        $best = $this->plan(33.5075, 36.2420, 33.5120, 36.2975)[0];

        $this->assertSame(['walk', 'ride', 'walk'], array_column($best['legs'], 'type'));
        $ride = $best['legs'][1];
        $this->assertSame('مزة جبل – كراجات', $ride['line']['name']);
        $this->assertSame('المزة جبل', $ride['board']['name']);
        $this->assertSame('المرجة', $ride['alight']['name']);
        $this->assertSame(21, $ride['minutes']);
        $this->assertSame(6, $ride['wait_min']); // typical microbus headway
        $this->assertSame(50, $best['fare']);
        $this->assertSame(0, $best['transfers']);
        $this->assertCount(5, $ride['path']); // 4 stops ridden + the boarding stop
    }

    public function test_one_change_between_lines(): void
    {
        // Near جرمانا -> near جسر الرئيس: microbus 7 to البرامكة, then bus B3.
        $options = $this->plan(33.4885, 36.3450, 33.5125, 36.2910);

        $transfer = collect($options)->firstWhere('transfers', 1);
        $this->assertNotNull($transfer);
        $lines = collect($transfer['legs'])->where('type', 'ride')->pluck('line.name')->values()->all();
        $this->assertSame(['جرمانا – البرامكة', 'البرامكة – ركن الدين'], $lines);
        $this->assertSame(70, $transfer['fare']);
    }

    public function test_never_changes_onto_the_same_line_going_back(): void
    {
        // ساحة الأمويين -> ساحة المرجة: line 12 direct; "12 then 12 back" is silly.
        foreach ($this->plan(33.5132, 36.2771, 33.5115, 36.2985) as $option) {
            $codes = collect($option['legs'])->where('type', 'ride')->pluck('line.code');
            $this->assertSame($codes->unique()->count(), $codes->count(), $codes->join(' > '));
        }
    }

    public function test_live_vehicle_sets_the_wait(): void
    {
        // A line-12 microbus at ساحة الأمويين (minute 12) is 5 minutes from
        // جسر الرئيس (minute 17).
        $vehicle = TransitVehicle::whereHas('line', fn ($q) => $q->where('name', 'مزة جبل – كراجات'))->first();
        $vehicle->forceFill(['lat' => 33.5132, 'lng' => 36.2771, 'location_updated_at' => now()])->save();

        // Standing next to جسر الرئيس (1 min walk), going to شارع الثورة.
        $best = $this->plan(33.5123, 36.2905, 33.5180, 36.3005)[0];
        $ride = $best['legs'][1];
        $this->assertSame($vehicle->plate_number, $ride['next_plate']);
        $this->assertSame(4, $ride['wait_min']); // arrives in 5, we're there in 1
    }

    public function test_intercity_trip_uses_a_taxi_to_the_garage_and_the_timetable(): void
    {
        // From ساحة الأمويين to Aleppo at 09:00: next coach leaves at 11:00.
        $best = $this->plan(33.5132, 36.2771, 36.1700, 37.1350)[0];

        $this->assertSame('taxi', $best['legs'][0]['type']);
        $ride = $best['legs'][1];
        $this->assertSame('كراج البولمان', $ride['board']['name']);
        $this->assertSame('2026-11-14T11:00:00+03:00', $ride['departs_at']);
    }

    public function test_no_bus_for_a_short_walk(): void
    {
        $this->assertSame([], $this->plan(33.5132, 36.2771, 33.5135, 36.2775));
    }

    public function test_no_options_where_there_are_no_lines(): void
    {
        // Deir ez-Zor: nothing nearby.
        $this->assertSame([], $this->plan(35.3359, 40.1408, 35.3400, 40.1500));
    }
}
