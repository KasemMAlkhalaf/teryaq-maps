<?php

namespace App\Http\Controllers\Taxi;

use App\Http\Controllers\Controller;
use App\Models\Ride;
use App\Services\Payments\TeryaqBank;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * POST /api/payments/teryaq-bank/webhook — Teryaq Bank says a ride was paid
 * (or the request expired). Only signed, recent requests count; repeats are
 * harmless. 2xx tells the bank to stop retrying.
 */
class BankWebhookController extends Controller
{
    public function __invoke(Request $request): JsonResponse
    {
        $body = $request->getContent();
        if (! TeryaqBank::verify($request->header('Teryaq-Signature'), $body)) {
            return response()->json(['message' => 'Invalid signature.'], 400);
        }
        $event = json_decode($body, true) ?: [];
        $data = $event['data'] ?? [];
        $ride = Ride::where('payment_reference', (string) ($data['id'] ?? ''))->first();
        if ($ride === null) {
            return response()->json(['received' => true]); // not ours (another app's payment)
        }

        match ($event['type'] ?? null) {
            'payment.succeeded' => (int) ($data['amount_minor'] ?? 0) === TeryaqBank::amountMinor($ride->fare)
                ? $ride->update(['payment_status' => 'paid'])
                : abort(422, 'Amount does not match the fare.'),
            // Unpaid in time: the rider owes the driver cash instead.
            'payment.expired', 'payment.cancelled' => $ride->payment_status === 'pending' ? $ride->update(['payment_status' => 'failed']) : null,
            default => null,
        };

        return response()->json(['received' => true]);
    }
}
