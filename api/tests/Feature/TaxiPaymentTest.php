<?php

namespace Tests\Feature;

use App\Models\Driver;
use App\Models\Ride;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Paying a taxi ride from a Teryaq Bank wallet (the bank is faked here). */
class TaxiPaymentTest extends TestCase
{
    use RefreshDatabase;

    private const TRIP = [
        'pickup' => ['lat' => 33.5114, 'lng' => 36.3066, 'label' => 'الجامع الأموي'],
        'dropoff' => ['lat' => 33.5115, 'lng' => 36.3020, 'label' => 'قلعة دمشق'],
    ];

    private const SECRET = 'whsec_taxi_test';

    private int $bankStatus = 201;

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'services.teryaq_bank.url' => 'https://bank.test',
            'services.teryaq_bank.api_key' => 'tbk_taxi.secret',
            'services.teryaq_bank.webhook_secret' => self::SECRET,
        ]);
        Http::fake([
            'bank.test/*' => fn () => $this->bankStatus === 201
                ? Http::response(['data' => ['id' => 'pi_ride_1', 'status' => 'requires_payment']], 201)
                : Http::response(['error' => ['code' => 'merchant_inactive']], $this->bankStatus),
            '*' => Http::response(['routes' => [['distance' => 3000, 'duration' => 600]]]),
        ]);
    }

    /** Orders a wallet-paid ride and drives it to the end; returns [rider, driver, ride id]. */
    private function finishedRide(string $method = 'teryaq_pay'): array
    {
        $rider = User::factory()->create(['name' => 'سلمى']);
        $driver = $this->onlineDriver();
        Sanctum::actingAs($rider);
        $id = $this->postJson('/api/taxi/rides', self::TRIP + ['payment_method' => $method])
            ->assertCreated()->assertJsonPath('ride.payment.method', $method)->json('ride.id');
        Sanctum::actingAs($driver->user);
        foreach (['accept', 'arrived', 'start'] as $step) {
            $this->postJson("/api/driver/rides/{$id}/{$step}")->assertOk();
        }
        $this->postJson("/api/driver/rides/{$id}/complete")->assertOk()->assertJsonPath('ride.status', 'completed');

        return [$rider, $driver, $id];
    }

    private function webhook(string $type, array $data, string $secret = self::SECRET)
    {
        $body = json_encode(['id' => 'evt_1', 'type' => $type, 'data' => $data]);
        $t = now()->getTimestamp();

        return $this->call('POST', '/api/payments/teryaq-bank/webhook', [], [], [], [
            'CONTENT_TYPE' => 'application/json',
            'HTTP_TERYAQ_SIGNATURE' => "t=$t,v1=".hash_hmac('sha256', "$t.$body", $secret),
        ], $body);
    }

    public function test_the_quote_offers_wallet_payment_only_when_the_bank_is_connected(): void
    {
        Sanctum::actingAs(User::factory()->create());
        $this->postJson('/api/taxi/quote', self::TRIP)->assertJsonPath('quote.payment_methods', ['cash', 'teryaq_pay']);

        config(['services.teryaq_bank.api_key' => null]);
        $this->postJson('/api/taxi/quote', self::TRIP)->assertJsonPath('quote.payment_methods', ['cash']);
        $this->postJson('/api/taxi/rides', self::TRIP + ['payment_method' => 'teryaq_pay'])->assertStatus(422);
    }

    public function test_at_the_end_of_a_wallet_ride_the_bank_is_asked_and_the_signed_webhook_marks_it_paid(): void
    {
        [$rider, , $id] = $this->finishedRide();
        $fare = Ride::find($id)->fare;

        // The bank was asked for the fare, converted to its (old-pound) minor units, once per ride.
        Http::assertSent(fn (HttpRequest $r) => str_ends_with($r->url(), '/merchant-api/payments')
            && $r['amount_minor'] === $fare * 10000
            && $r['reference'] === "RIDE-{$id}"
            && $r->header('Idempotency-Key')[0] === "teryaq-ride-{$id}");

        Sanctum::actingAs($rider);
        $this->getJson("/api/taxi/rides/{$id}")
            ->assertJsonPath('ride.payment.status', 'pending')
            ->assertJsonPath('ride.payment.link', 'teryaqpay://pay/pi_ride_1');

        $this->webhook('payment.succeeded', ['id' => 'pi_ride_1', 'amount_minor' => $fare * 10000], 'wrong')->assertStatus(400);
        $this->webhook('payment.succeeded', ['id' => 'pi_ride_1', 'amount_minor' => 5])->assertStatus(422);
        $this->webhook('payment.succeeded', ['id' => 'pi_ride_1', 'amount_minor' => $fare * 10000])->assertOk();
        $this->webhook('payment.succeeded', ['id' => 'pi_ride_1', 'amount_minor' => $fare * 10000])->assertOk(); // repeat

        $this->getJson("/api/taxi/rides/{$id}")
            ->assertJsonPath('ride.payment.status', 'paid')
            ->assertJsonPath('ride.payment.label', 'مدفوعة من ترياق بنك')
            ->assertJsonPath('ride.payment.link', null);
    }

    public function test_if_the_bank_is_down_or_the_request_expires_the_rider_pays_cash(): void
    {
        $this->bankStatus = 503;
        [$rider, $driver, $id] = $this->finishedRide();
        // The driver sees it right away and collects cash.
        Sanctum::actingAs($driver->user);
        $this->assertSame('failed', Ride::find($id)->payment_status);

        $this->bankStatus = 201;
        [, , $id2] = $this->finishedRide();
        $this->webhook('payment.expired', ['id' => 'pi_ride_1'])->assertOk();
        Sanctum::actingAs($rider);
        $this->assertSame('failed', Ride::find($id2)->payment_status);
    }

    public function test_cash_rides_never_touch_the_bank(): void
    {
        [$rider, , $id] = $this->finishedRide('cash');

        Http::assertNotSent(fn (HttpRequest $r) => str_contains($r->url(), 'bank.test'));
        Sanctum::actingAs($rider);
        $this->getJson("/api/taxi/rides/{$id}")->assertJsonPath('ride.payment.status', 'cash')->assertJsonPath('ride.payment.label', 'نقداً للسائق');
    }

    private function onlineDriver(): Driver
    {
        $driver = User::factory()->create()->driver()->create([
            'vehicle_make' => 'كيا', 'vehicle_model' => 'ريو', 'vehicle_color' => 'أصفر', 'plate_number' => 'دمشق '.random_int(100000, 999999),
        ]);
        $driver->forceFill([
            'status' => Driver::APPROVED, 'approved_at' => now(), 'is_online' => true,
            'lat' => 33.515, 'lng' => 36.31, 'location_updated_at' => now(),
        ])->save();

        return $driver;
    }
}
