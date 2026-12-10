<?php

namespace App\Http\Controllers\Taxi;

use App\Http\Controllers\Controller;
use App\Models\Ride;
use App\Services\Payments\TeryaqBank;
use App\Services\Taxi\TripEstimator;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The rider's side of Teryaq Taxi. */
class RideController extends Controller
{
    public function __construct(private TripEstimator $estimator) {}

    /** Expected distance, time and fare, before ordering. */
    public function quote(Request $request): JsonResponse
    {
        $data = $request->validate(TaxiRules::trip(), TaxiRules::messages());

        return response()->json(['quote' => $this->estimate($data) + [
            'payment_methods' => TeryaqBank::enabled() ? ['cash', 'teryaq_pay'] : ['cash'],
        ]]);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate(TaxiRules::trip(labels: true) + [
            'payment_method' => ['nullable', 'in:cash,teryaq_pay'],
        ], TaxiRules::messages());
        $user = $request->user();
        $method = $data['payment_method'] ?? 'cash';
        if ($method === 'teryaq_pay' && ! TeryaqBank::enabled()) {
            abort(422, 'الدفع بترياق بنك غير متاح حالياً. اختر الدفع نقداً.');
        }

        Ride::expireStale();
        if (Ride::where('rider_id', $user->id)->whereIn('status', Ride::ACTIVE)->exists()) {
            abort(409, 'عندك طلب تكسي جاري. ألغيه أولاً لتطلب غيره.');
        }

        $estimate = $this->estimate($data);
        $ride = Ride::create([
            'rider_id' => $user->id,
            'status' => Ride::REQUESTED,
            'pickup_lat' => $data['pickup']['lat'],
            'pickup_lng' => $data['pickup']['lng'],
            'pickup_label' => $data['pickup']['label'],
            'dropoff_lat' => $data['dropoff']['lat'],
            'dropoff_lng' => $data['dropoff']['lng'],
            'dropoff_label' => $data['dropoff']['label'],
            'distance_m' => $estimate['distance_m'],
            'duration_s' => $estimate['duration_s'],
            'fare' => $estimate['fare'],
            'payment_method' => $method,
        ]);

        return response()->json(['ride' => $ride->refresh()->toRiderJson()], 201);
    }

    /**
     * The ride the app should show: one in progress, or one that just ended
     * and hasn't been rated yet (so the app can ask for a rating).
     */
    public function current(Request $request): JsonResponse
    {
        Ride::expireStale();
        $userId = $request->user()->id;

        $ride = Ride::with('driver.user')->where('rider_id', $userId)
            ->whereIn('status', Ride::ACTIVE)->latest('id')->first()
            ?? Ride::with('driver.user')->where('rider_id', $userId)
                ->where('status', Ride::COMPLETED)->whereNull('rating')
                ->where('completed_at', '>', now()->subMinutes(30))
                ->latest('id')->first();

        return response()->json(['ride' => $ride?->toRiderJson()]);
    }

    public function show(Request $request, Ride $ride): JsonResponse
    {
        $this->authorizeRider($request, $ride);

        return response()->json(['ride' => $ride->toRiderJson()]);
    }

    public function cancel(Request $request, Ride $ride): JsonResponse
    {
        $this->authorizeRider($request, $ride);
        if (! in_array($ride->status, [Ride::REQUESTED, Ride::ACCEPTED, Ride::ARRIVED], true)) {
            abort(409, 'ما فيك تلغي رحلة بلشت أو خلصت.');
        }

        $ride->update([
            'status' => Ride::CANCELLED,
            'cancelled_at' => now(),
            'cancelled_by' => 'rider',
        ]);

        return response()->json(['ride' => $ride->toRiderJson()]);
    }

    public function rate(Request $request, Ride $ride): JsonResponse
    {
        $this->authorizeRider($request, $ride);
        $data = $request->validate([
            'rating' => ['required', 'integer', 'between:1,5'],
            'comment' => ['nullable', 'string', 'max:500'],
        ], [
            'rating.*' => 'اختر تقييمًا من 1 إلى 5 نجوم.',
            'comment.max' => 'التعليق طويل كتير (500 حرف كحد أقصى).',
        ]);

        if ($ride->status !== Ride::COMPLETED || ! $ride->driver_id) {
            abort(409, 'بتقدر تقيّم الرحلة بس بعد ما تخلص.');
        }
        if ($ride->rating !== null) {
            abort(409, 'قيّمت هالرحلة من قبل.');
        }

        $ride->update([
            'rating' => $data['rating'],
            'rating_comment' => $data['comment'] ?? null,
        ]);

        return response()->json(['ride' => $ride->toRiderJson()]);
    }

    private function authorizeRider(Request $request, Ride $ride): void
    {
        // 404 rather than 403, so ride ids can't be probed.
        abort_unless((int) $ride->rider_id === $request->user()->id, 404);
        $ride->load('driver.user');
    }

    private function estimate(array $data): array
    {
        return $this->estimator->estimate(
            $data['pickup']['lat'], $data['pickup']['lng'],
            $data['dropoff']['lat'], $data['dropoff']['lng'],
        );
    }
}
