<?php

namespace App\Services\Payments;

use App\Models\Ride;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Teryaq Taxi as a merchant of Teryaq Bank (a separate service): it asks the
 * bank for a payment when a wallet-paid ride ends, and the bank's signed
 * webhook says when the rider has paid. Same public merchant API as Teryaq
 * Market; no card data or wallet balances ever pass through here.
 *
 * Currency: taxi fares are in the NEW Syrian pound; the bank currently keeps
 * amounts in the old pound scale. `minor_per_fare_unit` converts (default:
 * 1 new pound = 100 old pounds = 10,000 minor units). Change it in one place
 * when the bank moves to the new pound.
 */
class TeryaqBank
{
    public static function enabled(): bool
    {
        return filled(config('services.teryaq_bank.api_key')) && filled(config('services.teryaq_bank.webhook_secret'));
    }

    public static function amountMinor(int $fare): int
    {
        return $fare * (int) config('services.teryaq_bank.minor_per_fare_unit');
    }

    /** Asks the bank for this ride's payment; true when the request exists. */
    public function requestPayment(Ride $ride): bool
    {
        $cfg = config('services.teryaq_bank');
        try {
            $response = Http::baseUrl(rtrim((string) $cfg['url'], '/').'/api/v1/')
                ->timeout((int) $cfg['timeout'])
                ->withToken((string) $cfg['api_key'])
                ->acceptJson()
                ->withHeaders(['Idempotency-Key' => "teryaq-ride-{$ride->id}"])
                ->post('merchant-api/payments', [
                    'amount_minor' => self::amountMinor($ride->fare),
                    'reference' => "RIDE-{$ride->id}",
                    'description' => "رحلة ترياق تاكسي: {$ride->pickup_label} ← {$ride->dropoff_label}",
                    'expires_in_minutes' => 60,
                ]);
        } catch (ConnectionException $e) {
            Log::warning('Teryaq Bank unreachable for ride '.$ride->id.': '.$e->getMessage());

            return false;
        }
        if (! $response->successful()) {
            Log::warning("Teryaq Bank refused ride {$ride->id}: HTTP {$response->status()} ".$response->body());

            return false;
        }
        $ride->update(['payment_status' => 'pending', 'payment_reference' => $response->json('data.id')]);

        return true;
    }

    /** `Teryaq-Signature: t={unix},v1=HMAC-SHA256(secret, "{t}.{body}")`, at most 5 minutes old. */
    public static function verify(?string $header, string $body): bool
    {
        $secret = (string) config('services.teryaq_bank.webhook_secret');
        if ($header === null || $secret === '' || ! preg_match('/^t=(\d+),v1=([0-9a-f]{64})$/', $header, $m)) {
            return false;
        }
        if (abs(now()->getTimestamp() - (int) $m[1]) > 300) {
            return false;
        }

        return hash_equals(hash_hmac('sha256', $m[1].'.'.$body, $secret), $m[2]);
    }

    public static function payload(string $reference): string
    {
        return 'teryaqpay://pay/'.$reference;
    }
}
