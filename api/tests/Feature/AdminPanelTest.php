<?php

namespace Tests\Feature;

use App\Filament\Pages\Auth\Login;
use App\Filament\Pages\LiveMap;
use App\Filament\Pages\TaxiSettings;
use App\Filament\Resources\Drivers\Pages\ListDrivers;
use App\Filament\Resources\Rides\Pages\ListRides;
use App\Filament\Resources\Rides\Pages\ViewRide;
use App\Filament\Resources\TransitLines\Pages\EditTransitLine;
use App\Filament\Resources\TransitVehicles\Pages\ManageTransitVehicles;
use App\Filament\Resources\Users\Pages\EditUser;
use App\Filament\Resources\Users\Pages\ListUsers;
use App\Models\Driver;
use App\Models\Ride;
use App\Models\Setting;
use App\Models\TransitLine;
use App\Models\TransitVehicle;
use App\Models\User;
use App\Support\SyrianPhone;
use App\Support\TransitDemo;
use Filament\Actions\Testing\TestAction;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Livewire\Livewire;
use Tests\TestCase;

class AdminPanelTest extends TestCase
{
    use RefreshDatabase;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        Http::fake(fn () => Http::response(['routes' => [['distance' => 3000, 'duration' => 600]]]));
        $this->admin = User::factory()->create(['phone' => '+963911000000', 'password' => 'admin1234']);
        $this->admin->forceFill(['is_admin' => true])->save();
    }

    public function test_guests_are_sent_to_login_and_riders_are_refused(): void
    {
        $this->get('/admin')->assertRedirect('/admin/login');

        $this->actingAs(User::factory()->create())->get('/admin')->assertForbidden();
    }

    public function test_admin_logs_in_with_phone_in_any_format(): void
    {
        Livewire::test(Login::class)
            ->fillForm(['phone' => '0911 000 000', 'password' => 'admin1234'])
            ->call('authenticate')
            ->assertHasNoFormErrors();

        $this->assertAuthenticatedAs($this->admin);
    }

    public function test_non_admins_cannot_log_in_to_the_panel(): void
    {
        User::factory()->create(['phone' => '+963922000000', 'password' => 'rider1234']);

        Livewire::test(Login::class)
            ->fillForm(['phone' => '0922000000', 'password' => 'rider1234'])
            ->call('authenticate')
            ->assertHasFormErrors(['phone']);

        $this->assertGuest();
    }

    public function test_every_page_loads(): void
    {
        $ride = $this->completedRide();
        $this->actingAs($this->admin);

        foreach ([
            '/admin',
            '/admin/users',
            '/admin/users/create',
            "/admin/users/{$ride->rider_id}",
            '/admin/drivers',
            "/admin/drivers/{$ride->driver_id}",
            '/admin/rides',
            "/admin/rides/{$ride->id}",
            '/admin/taxi-settings',
            '/admin/live-map',
        ] as $url) {
            $this->get($url)->assertOk();
        }
    }

    public function test_staff_find_users_by_phone_however_they_type_it(): void
    {
        $salma = User::factory()->create(['name' => 'سلمى', 'phone' => '+963944123456']);
        $other = User::factory()->create(['name' => 'رامي', 'phone' => '+963955000111']);
        $this->actingAs($this->admin);

        foreach (['0944 123', '٠٩٤٤١٢٣', '+963944123', 'سلمى'] as $search) {
            Livewire::test(ListUsers::class)
                ->searchTable($search)
                ->assertCanSeeTableRecords([$salma])
                ->assertCanNotSeeTableRecords([$other]);
        }

        $this->assertSame('0944 123 456', SyrianPhone::format('+963944123456'));
    }

    public function test_ride_tabs_and_filters_narrow_the_list(): void
    {
        $waiting = $this->ride(['status' => Ride::REQUESTED]);
        $badTrip = $this->completedRide();
        $badTrip->update(['rating' => 1]);
        $goodTrip = $this->completedRide();
        $this->actingAs($this->admin);

        Livewire::test(ListRides::class)
            ->set('activeTab', 'active')
            ->assertCanSeeTableRecords([$waiting])
            ->assertCanNotSeeTableRecords([$badTrip, $goodTrip])
            ->set('activeTab', 'all')
            ->filterTable('low_rating')
            ->assertCanSeeTableRecords([$badTrip])
            ->assertCanNotSeeTableRecords([$waiting, $goodTrip]);
    }

    public function test_transit_pages_load_and_tracker_codes_are_issued(): void
    {
        TransitDemo::seed();
        $line = TransitLine::where('type', 'intercity')->first();
        $vehicle = TransitVehicle::first();
        $this->actingAs($this->admin);

        foreach (['/admin/transit-lines', "/admin/transit-lines/{$line->id}/edit", '/admin/transit-lines/create',
            '/admin/transit-stops', '/admin/transit-vehicles'] as $url) {
            $this->get($url)->assertOk();
        }

        Livewire::test(ManageTransitVehicles::class)
            ->callAction(TestAction::make('trackerCode')->table($vehicle))
            ->assertNotified();
        $this->assertNotNull($vehicle->fresh()->tracker_token_hash);

        $map = (new LiveMap)->mapData();
        $this->assertCount(TransitVehicle::count(), $map['buses']);
    }

    public function test_admin_edits_a_lines_stops_in_order(): void
    {
        TransitDemo::seed();
        $line = TransitLine::where('code', '7')->first(); // جرمانا – البرامكة
        $stops = $line->stops->pluck('id')->all();
        $this->actingAs($this->admin);

        // Drop the middle two stops: just the two ends, 20 minutes apart.
        Livewire::test(EditTransitLine::class, ['record' => $line->id])
            ->fillForm([
                'lineStops' => [
                    ['stop_id' => $stops[0], 'minutes_from_start' => 0],
                    ['stop_id' => $stops[3], 'minutes_from_start' => 20],
                ],
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $fresh = $line->fresh()->stops;
        $this->assertSame([$stops[0], $stops[3]], $fresh->pluck('id')->all());
        $this->assertSame(20, $fresh->last()->pivot->minutes_from_start);
    }

    public function test_approving_a_driver_from_the_table(): void
    {
        $driver = $this->driver(Driver::PENDING);
        $this->actingAs($this->admin);

        Livewire::test(ListDrivers::class)
            ->callAction(TestAction::make('approve')->table($driver));

        $this->assertSame(Driver::APPROVED, $driver->fresh()->status);
    }

    public function test_suspending_a_driver_returns_their_ride_to_the_queue(): void
    {
        $driver = $this->driver(Driver::APPROVED);
        $ride = $this->ride(['driver_id' => $driver->id, 'status' => Ride::ACCEPTED]);

        $driver->suspend();

        $this->assertSame(Driver::SUSPENDED, $driver->fresh()->status);
        $this->assertSame(Ride::REQUESTED, $ride->fresh()->status);
        $this->assertNull($ride->fresh()->driver_id);
    }

    public function test_suspended_users_are_locked_out_of_the_app(): void
    {
        $user = User::factory()->create(['phone' => '+963933000000', 'password' => 'secret123']);
        $token = $user->createToken('phone')->plainTextToken;
        $this->actingAs($this->admin);

        Livewire::test(ListUsers::class)
            ->callAction(TestAction::make('suspend')->table($user), ['reason' => 'إساءة للسائقين']);

        $this->assertTrue($user->fresh()->isSuspended());
        $this->assertSame(0, $user->tokens()->count(), 'all devices signed out');

        $this->app['auth']->forgetGuards();
        $this->withToken($token)->getJson('/api/auth/me')->assertUnauthorized();
        $this->postJson('/api/auth/login', ['phone' => '0933000000', 'password' => 'secret123'])
            ->assertUnprocessable()
            ->assertJsonPath('errors.phone.0', 'حسابك موقوف. تواصل مع ترياق.');
    }

    public function test_suspended_token_holders_get_403(): void
    {
        $user = User::factory()->create();
        $user->forceFill(['suspended_at' => now()])->save();

        Sanctum::actingAs($user);
        $this->getJson('/api/taxi/rides/current')
            ->assertForbidden()
            ->assertJsonPath('message', 'حسابك موقوف. تواصل مع ترياق.');
    }

    public function test_admins_cannot_remove_their_own_admin_rights(): void
    {
        $this->actingAs($this->admin);

        Livewire::test(EditUser::class, ['record' => $this->admin->id])
            ->fillForm(['is_admin' => false])
            ->call('save');

        $this->assertTrue($this->admin->fresh()->is_admin);
    }

    public function test_fares_changed_in_the_panel_apply_to_new_quotes(): void
    {
        $this->actingAs($this->admin);

        Livewire::test(TaxiSettings::class)
            ->fillForm([
                'base' => 100,
                'per_km' => 50,
                'per_minute' => 0,
                'minimum' => 0,
                'round_to' => 10,
                'dispatch_radius_km' => 3,
                'request_ttl_minutes' => 5,
            ])
            ->call('save')
            ->assertHasNoFormErrors();

        $this->assertSame(3000, Setting::taxi('dispatch_radius_m'));

        // 100 + 50 * 3 km = 250
        Sanctum::actingAs(User::factory()->create());
        $this->postJson('/api/taxi/quote', [
            'pickup' => ['lat' => 33.51, 'lng' => 36.30],
            'dropoff' => ['lat' => 33.52, 'lng' => 36.29],
        ])->assertJsonPath('quote.fare', 250);
    }

    public function test_admin_can_cancel_an_active_ride(): void
    {
        $ride = $this->ride(['status' => Ride::REQUESTED]);
        $this->actingAs($this->admin);

        Livewire::test(ViewRide::class, ['record' => $ride->id])->callAction('cancel');

        $this->assertSame(Ride::CANCELLED, $ride->fresh()->status);
        $this->assertSame('admin', $ride->fresh()->cancelled_by);
    }

    public function test_live_map_shows_online_drivers_and_waiting_requests(): void
    {
        $this->driver(Driver::APPROVED, online: true);
        $this->driver(Driver::APPROVED, online: false);
        $this->ride(['status' => Ride::REQUESTED]);

        $data = (new LiveMap)->mapData();

        $this->assertCount(1, $data['drivers']);
        $this->assertCount(1, $data['requests']);
    }

    private function driver(string $status, bool $online = false): Driver
    {
        $driver = User::factory()->create()->driver()->create([
            'vehicle_make' => 'كيا',
            'vehicle_model' => 'ريو',
            'vehicle_color' => 'أصفر',
            'plate_number' => 'دمشق '.fake()->unique()->numerify('######'),
        ]);
        $driver->forceFill([
            'status' => $status,
            'is_online' => $online,
            'lat' => 33.51,
            'lng' => 36.30,
            'location_updated_at' => $online ? now() : null,
        ])->save();

        return $driver;
    }

    private function ride(array $attributes = []): Ride
    {
        return Ride::create($attributes + [
            'rider_id' => User::factory()->create()->id,
            'status' => Ride::REQUESTED,
            'pickup_lat' => 33.5114, 'pickup_lng' => 36.3066, 'pickup_label' => 'الجامع الأموي',
            'dropoff_lat' => 33.5115, 'dropoff_lng' => 36.3020, 'dropoff_label' => 'قلعة دمشق',
            'distance_m' => 3000, 'duration_s' => 600, 'fare' => 140,
        ]);
    }

    private function completedRide(): Ride
    {
        return $this->ride([
            'driver_id' => $this->driver(Driver::APPROVED)->id,
            'status' => Ride::COMPLETED,
            'accepted_at' => now(),
            'completed_at' => now(),
            'rating' => 4,
        ]);
    }
}
