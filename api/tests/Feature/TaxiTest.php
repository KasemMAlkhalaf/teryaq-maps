<?php

namespace Tests\Feature;

use App\Models\Driver;
use App\Models\Ride;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class TaxiTest extends TestCase
{
    use RefreshDatabase;

    // Umayyad Mosque -> Damascus Citadel, roughly.
    private const TRIP = [
        'pickup' => ['lat' => 33.5114, 'lng' => 36.3066, 'label' => 'الجامع الأموي'],
        'dropoff' => ['lat' => 33.5115, 'lng' => 36.3020, 'label' => 'قلعة دمشق'],
    ];

    private bool $routingUp = true;

    protected function setUp(): void
    {
        parent::setUp();
        Http::fake(fn () => $this->routingUp
            ? Http::response(['routes' => [['distance' => 3000, 'duration' => 600]]])
            : Http::response('', 503));
    }

    public function test_quote_uses_road_distance_and_tariff(): void
    {
        Sanctum::actingAs(User::factory()->create());

        // 50 base + 20 * 3 km + 3 * 10 min = 140
        $this->postJson('/api/taxi/quote', self::TRIP)
            ->assertOk()
            ->assertJsonPath('quote.distance_m', 3000)
            ->assertJsonPath('quote.duration_s', 600)
            ->assertJsonPath('quote.fare', 140);
    }

    public function test_quote_falls_back_to_straight_line_when_routing_is_down(): void
    {
        $this->routingUp = false;
        Sanctum::actingAs(User::factory()->create());

        $quote = $this->postJson('/api/taxi/quote', self::TRIP)->assertOk()->json('quote');

        $this->assertGreaterThan(400, $quote['distance_m']);
        $this->assertSame(100, $quote['fare']); // the minimum fare
    }

    public function test_quote_rejects_points_outside_syria(): void
    {
        Sanctum::actingAs(User::factory()->create());

        $trip = self::TRIP;
        $trip['dropoff']['lat'] = 30.0; // Cairo-ish

        $this->postJson('/api/taxi/quote', $trip)
            ->assertJsonValidationErrors(['dropoff.lat' => 'الخدمة متاحة داخل سوريا فقط.']);
    }

    public function test_taxi_needs_an_account(): void
    {
        $this->postJson('/api/taxi/rides', self::TRIP)->assertUnauthorized();
    }

    public function test_full_ride_from_request_to_rating(): void
    {
        $rider = User::factory()->create(['name' => 'سلمى']);
        $driver = $this->onlineDriver();

        // Rider orders; the server sets the fare, not the app.
        Sanctum::actingAs($rider);
        $rideId = $this->postJson('/api/taxi/rides', self::TRIP + ['fare' => 1])
            ->assertCreated()
            ->assertJsonPath('ride.status', 'requested')
            ->assertJsonPath('ride.fare', 140)
            ->assertJsonPath('ride.driver', null)
            ->json('ride.id');

        $this->postJson('/api/taxi/rides', self::TRIP)->assertConflict();

        // Driver nearby sees it without the rider's phone, then accepts.
        Sanctum::actingAs($driver->user);
        $this->getJson('/api/driver/rides/available')
            ->assertOk()
            ->assertJsonCount(1, 'rides')
            ->assertJsonPath('rides.0.id', $rideId)
            ->assertJsonMissingPath('rides.0.rider');

        $this->postJson("/api/driver/rides/{$rideId}/accept")
            ->assertOk()
            ->assertJsonPath('ride.status', 'accepted')
            ->assertJsonPath('ride.rider.name', 'سلمى');

        // Rider now sees the driver, the car and an arrival estimate.
        Sanctum::actingAs($rider);
        $this->getJson('/api/taxi/rides/current')
            ->assertJsonPath('ride.status', 'accepted')
            ->assertJsonPath('ride.driver.vehicle.plate', 'دمشق 123456')
            ->assertJsonPath('ride.driver.location.lat', 33.515)
            ->assertJsonStructure(['ride' => ['driver_eta_s']]);

        // Steps must go in order.
        Sanctum::actingAs($driver->user);
        $this->postJson("/api/driver/rides/{$rideId}/complete")->assertConflict();
        $this->postJson("/api/driver/rides/{$rideId}/arrived")->assertJsonPath('ride.status', 'arrived');
        $this->postJson("/api/driver/rides/{$rideId}/start")->assertJsonPath('ride.status', 'in_progress');
        $this->postJson("/api/driver/rides/{$rideId}/complete")->assertJsonPath('ride.status', 'completed');

        // Rider can't cancel a finished ride, but is asked to rate it once.
        Sanctum::actingAs($rider);
        $this->postJson("/api/taxi/rides/{$rideId}/cancel")->assertConflict();
        $this->getJson('/api/taxi/rides/current')->assertJsonPath('ride.status', 'completed');

        $this->postJson("/api/taxi/rides/{$rideId}/rate", ['rating' => 5, 'comment' => 'سائق محترم'])
            ->assertOk()
            ->assertJsonPath('ride.rating', 5)
            ->assertJsonPath('ride.driver.rating.average', 5);
        $this->postJson("/api/taxi/rides/{$rideId}/rate", ['rating' => 1])->assertConflict();
        $this->getJson('/api/taxi/rides/current')->assertJsonPath('ride', null);
    }

    public function test_only_one_driver_gets_a_ride(): void
    {
        $ride = $this->requestRide();
        $first = $this->onlineDriver();
        $second = $this->onlineDriver('حلب 987654');

        Sanctum::actingAs($first->user);
        $this->postJson("/api/driver/rides/{$ride->id}/accept")->assertOk();

        Sanctum::actingAs($second->user);
        $this->postJson("/api/driver/rides/{$ride->id}/accept")
            ->assertConflict()
            ->assertJsonPath('message', 'الطلب أخدو سائق تاني أو انلغى.');
        $this->getJson('/api/driver/rides/available')->assertJsonCount(0, 'rides');
    }

    public function test_far_away_drivers_do_not_see_the_request(): void
    {
        $this->requestRide();
        $aleppo = $this->onlineDriver(lat: 36.2021, lng: 37.1343);

        Sanctum::actingAs($aleppo->user);
        $this->getJson('/api/driver/rides/available')->assertJsonCount(0, 'rides');
    }

    public function test_driver_can_release_a_ride_back_to_the_queue(): void
    {
        $ride = $this->requestRide();
        $driver = $this->onlineDriver();

        Sanctum::actingAs($driver->user);
        $this->postJson("/api/driver/rides/{$ride->id}/accept")->assertOk();
        $this->postJson("/api/driver/rides/{$ride->id}/release")->assertOk();

        $this->assertSame('requested', $ride->fresh()->status);
        $this->assertNull($ride->fresh()->driver_id);
    }

    public function test_unanswered_requests_expire(): void
    {
        $ride = $this->requestRide();
        $this->travel(11)->minutes();

        Sanctum::actingAs($ride->rider);
        $this->getJson('/api/taxi/rides/current')->assertJsonPath('ride', null);
        $this->assertSame('timeout', $ride->fresh()->cancelled_by);
    }

    public function test_riders_cannot_see_other_riders_rides(): void
    {
        $ride = $this->requestRide();

        Sanctum::actingAs(User::factory()->create());
        $this->getJson("/api/taxi/rides/{$ride->id}")->assertNotFound();
        $this->postJson("/api/taxi/rides/{$ride->id}/cancel")->assertNotFound();
    }

    public function test_driver_application_needs_approval(): void
    {
        $user = User::factory()->create(['phone' => '+963944000111']);
        Sanctum::actingAs($user);

        $this->postJson('/api/driver', [
            'vehicle_make' => 'كيا',
            'vehicle_model' => 'ريو',
            'vehicle_color' => 'أصفر',
            'plate_number' => 'دمشق 555',
        ])->assertCreated()->assertJsonPath('driver.status', 'pending');

        $this->postJson('/api/driver/availability', ['online' => true, 'lat' => 33.5, 'lng' => 36.3])
            ->assertForbidden()
            ->assertJsonPath('message', 'حسابك كسائق لسا قيد المراجعة.');

        $this->artisan('taxi:approve-driver', ['phone' => '0944 000 111'])->assertSuccessful();

        $this->postJson('/api/driver/availability', ['online' => true, 'lat' => 33.5, 'lng' => 36.3])
            ->assertOk()
            ->assertJsonPath('driver.is_online', true);
    }

    public function test_plate_numbers_are_unique(): void
    {
        $this->onlineDriver('دمشق 777');
        Sanctum::actingAs(User::factory()->create());

        $this->postJson('/api/driver', [
            'vehicle_make' => 'هيونداي',
            'vehicle_model' => 'أفانتي',
            'vehicle_color' => 'أبيض',
            'plate_number' => 'دمشق 777',
        ])->assertUnprocessable()->assertJsonPath('errors.plate_number.0', 'هاللوحة مسجّلة لسائق تاني.');
    }

    private function requestRide(): Ride
    {
        Sanctum::actingAs(User::factory()->create());
        $id = $this->postJson('/api/taxi/rides', self::TRIP)->assertCreated()->json('ride.id');

        return Ride::findOrFail($id);
    }

    private function onlineDriver(string $plate = 'دمشق 123456', float $lat = 33.515, float $lng = 36.31): Driver
    {
        $driver = User::factory()->create()->driver()->create([
            'vehicle_make' => 'كيا',
            'vehicle_model' => 'ريو',
            'vehicle_color' => 'أصفر',
            'plate_number' => $plate,
        ]);
        $driver->forceFill([
            'status' => Driver::APPROVED,
            'approved_at' => now(),
            'is_online' => true,
            'lat' => $lat,
            'lng' => $lng,
            'location_updated_at' => now(),
        ])->save();

        return $driver;
    }
}
