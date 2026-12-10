<?php

namespace Tests\Feature;

use App\Models\TransitLine;
use App\Models\TransitStop;
use App\Models\TransitVehicle;
use App\Support\Geo;
use App\Support\TransitDemo;
use App\Support\TransitImport;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

/** The real Damascus network file (database/data/damascus_transit.json). */
class DamascusNetworkTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Carbon::setTestNow('2026-11-15 09:00:00');
    }

    private function import(int $vehicles = 0): array
    {
        return TransitImport::fromFile(database_path('data/damascus_transit.json'), $vehicles);
    }

    private function plan(float $fromLat, float $fromLng, float $toLat, float $toLng): array
    {
        return $this->getJson("/api/transit/plan?from_lat=$fromLat&from_lng=$fromLng&to_lat=$toLat&to_lng=$toLng")
            ->assertOk()
            ->json('options');
    }

    public function test_import_loads_lines_stops_and_street_shapes(): void
    {
        $result = $this->import();

        $file = json_decode(file_get_contents(database_path('data/damascus_transit.json')), true);
        $this->assertSame(count($file['lines']), $result['lines']);
        $this->assertSame(TransitLine::count(), $result['lines']);
        $this->assertGreaterThan(50, TransitStop::count());
        // Every line has at least two stops in order and a street path.
        foreach (TransitLine::with('stops')->get() as $line) {
            $this->assertGreaterThanOrEqual(2, $line->stops->count(), $line->name);
            $this->assertGreaterThan($line->stops->count(), count($line->shape), $line->name);
            $minutes = $line->stops->pluck('pivot.minutes_from_start')->all();
            $sorted = $minutes;
            sort($sorted);
            $this->assertSame($sorted, $minutes, "$line->name: minutes go up along the line");
        }
        // OSM lines are marked as such; guessed ones as approximate.
        $this->assertTrue(TransitLine::where('name', 'سومرية – ثورة')->first()->isVerified());
        $this->assertFalse(TransitLine::where('name', 'برزة – جسر الرئيس')->first()->isVerified());
    }

    public function test_reimport_replaces_instead_of_duplicating_and_keeps_hand_made_lines(): void
    {
        TransitDemo::seed(); // demo city + intercity lines
        $manual = TransitLine::create(['name' => 'خط يدوي', 'type' => 'microbus', 'fare' => 10]);
        $intercity = TransitLine::where('type', 'intercity')->count();

        $this->import();
        $this->import();

        $this->assertSame($this->import()['lines'], TransitLine::whereNotNull('source')->count());
        $this->assertTrue($manual->exists && TransitLine::whereKey($manual->id)->exists());
        $this->assertSame($intercity, TransitLine::where('type', 'intercity')->count());
        $this->assertSame(0, TransitLine::where('operator', 'like', '%'.TransitDemo::TAG)
            ->where('type', '!=', 'intercity')->count(), 'demo city lines replaced');
    }

    public function test_rides_follow_the_streets(): void
    {
        $this->import();

        // Barzeh -> Kafrsouseh.
        $best = $this->plan(33.5519, 36.3260, 33.4985, 36.2805)[0];
        foreach (collect($best['legs'])->where('type', 'ride') as $ride) {
            $this->assertGreaterThan($ride['stops'] + 1, count($ride['path']), 'street path, not stop to stop');
        }
    }

    public function test_two_changes_when_needed(): void
    {
        $this->import();

        // Muhajireen -> Qadam: no line pair connects them.
        $best = $this->plan(33.5265, 36.2785, 33.4745, 36.2893)[0];
        $this->assertSame(2, $best['transfers']);
        $this->assertSame('القدم', collect($best['legs'])->where('type', 'ride')->last()['alight']['name']);
    }

    public function test_most_neighbourhood_pairs_have_an_option(): void
    {
        $this->import();
        $places = [
            'المزة 86' => [33.5056, 36.2437], 'ركن الدين' => [33.5400, 36.2988], 'باب توما' => [33.5137, 36.3152],
            'الميدان' => [33.4933, 36.2969], 'برزة' => [33.5519, 36.3260], 'جرمانا' => [33.4864, 36.3483],
            'قدسيا' => [33.5475, 36.2157], 'كفرسوسة' => [33.4985, 36.2805],
        ];
        $missing = [];
        foreach ($places as $a => $from) {
            foreach ($places as $b => $to) {
                if ($a !== $b && ! $this->plan($from[0], $from[1], $to[0], $to[1])) {
                    $missing[] = "$a → $b";
                }
            }
        }
        $this->assertSame([], $missing);
    }

    public function test_demo_vehicles_move_along_the_street_shape(): void
    {
        $this->import(vehicles: 1);
        TransitDemo::tick(3);

        $vehicle = TransitVehicle::whereHas('line', fn ($q) => $q->where('name', 'سومرية – ثورة'))->first();
        $line = $vehicle->line;
        $nearest = collect($line->shape)->min(fn ($p) => Geo::distance($p[0], $p[1], $vehicle->lat, $vehicle->lng));
        $this->assertLessThan(60, $nearest, 'on the street path');
    }
}
