<?php

namespace App\Http\Controllers\Taxi;

use App\Http\Controllers\Controller;
use App\Models\Driver;
use App\Models\Ride;
use App\Models\Setting;
use App\Services\Payments\TeryaqBank;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/** The driver's side of Teryaq Taxi. */
class DriverController extends Controller
{
    public function show(Request $request): JsonResponse
    {
        return response()->json(['driver' => $this->present($this->driverOf($request))]);
    }

    /** Apply to drive. Staff approve after checking the papers. */
    public function register(Request $request): JsonResponse
    {
        if ($this->driverOf($request)) {
            abort(409, 'أنت مسجّل كسائق من قبل.');
        }
        $data = $request->validate([
            'company' => ['nullable', 'string', 'max:100'],
            'vehicle_make' => ['required', 'string', 'max:50'],
            'vehicle_model' => ['required', 'string', 'max:50'],
            'vehicle_color' => ['required', 'string', 'max:30'],
            'plate_number' => ['required', 'string', 'max:30', Rule::unique('drivers', 'plate_number')],
        ], [
            'vehicle_make.required' => 'اكتب نوع السيارة.',
            'vehicle_model.required' => 'اكتب موديل السيارة.',
            'vehicle_color.required' => 'اكتب لون السيارة.',
            'plate_number.required' => 'اكتب رقم اللوحة.',
            'plate_number.unique' => 'هاللوحة مسجّلة لسائق تاني.',
            '*.max' => 'النص طويل كتير.',
        ]);

        $driver = $request->user()->driver()->create($data);

        return response()->json(['driver' => $this->present($driver->refresh())], 201);
    }

    /** Go online (with the current location) or offline. */
    public function availability(Request $request): JsonResponse
    {
        $driver = $this->approvedDriver($request);
        $online = $request->boolean('online');
        $data = $online ? $request->validate(TaxiRules::point(), TaxiRules::messages()) : [];

        $driver->forceFill(['is_online' => $online] + ($online ? $this->fix($data) : []))->save();

        return response()->json(['driver' => $this->present($driver)]);
    }

    public function location(Request $request): JsonResponse
    {
        $driver = $this->approvedDriver($request);
        $data = $request->validate(TaxiRules::point(), TaxiRules::messages());
        $driver->forceFill($this->fix($data))->save();

        return response()->json(['ok' => true]);
    }

    /** Open requests near the driver, nearest pickup first. */
    public function available(Request $request): JsonResponse
    {
        $driver = $this->approvedDriver($request);
        Ride::expireStale();

        if (! $driver->isAvailable() || $driver->currentRide()) {
            return response()->json(['rides' => []]);
        }

        $radius = (int) Setting::taxi('dispatch_radius_m');
        // Cheap bounding box in SQL, exact distance in PHP.
        $dLat = $radius / 111000;
        $dLng = $radius / (111000 * cos(deg2rad($driver->lat)));

        $rides = Ride::with('rider')
            ->where('status', Ride::REQUESTED)
            ->where('rider_id', '!=', $driver->user_id)
            ->whereBetween('pickup_lat', [$driver->lat - $dLat, $driver->lat + $dLat])
            ->whereBetween('pickup_lng', [$driver->lng - $dLng, $driver->lng + $dLng])
            ->get()
            ->map(fn (Ride $r) => $r->toDriverJson($driver))
            ->filter(fn ($r) => $r['distance_to_pickup_m'] <= $radius)
            ->sortBy('distance_to_pickup_m')
            ->take(20)
            ->values();

        return response()->json(['rides' => $rides]);
    }

    public function current(Request $request): JsonResponse
    {
        $driver = $this->approvedDriver($request);
        $ride = $driver->currentRide()?->load('rider');

        return response()->json(['ride' => $ride?->toDriverJson($driver)]);
    }

    public function accept(Request $request, Ride $ride): JsonResponse
    {
        $driver = $this->approvedDriver($request);
        if (! $driver->isAvailable()) {
            abort(409, 'شغّل وضع الاستقبال وفعّل الموقع لتقبل الطلبات.');
        }
        if ($driver->currentRide()) {
            abort(409, 'عندك رحلة جارية. خلّصها أولاً.');
        }
        if ((int) $ride->rider_id === $driver->user_id) {
            abort(409, 'ما فيك تقبل طلبك أنت.');
        }

        // Atomic: two drivers tapping at once can't both get the ride.
        $taken = Ride::whereKey($ride->id)
            ->where('status', Ride::REQUESTED)
            ->whereNull('driver_id')
            ->update([
                'status' => Ride::ACCEPTED,
                'driver_id' => $driver->id,
                'accepted_at' => now(),
            ]);
        if (! $taken) {
            abort(409, 'الطلب أخدو سائق تاني أو انلغى.');
        }

        return $this->rideResponse($ride, $driver);
    }

    public function arrived(Request $request, Ride $ride): JsonResponse
    {
        return $this->advance($request, $ride, Ride::ACCEPTED, Ride::ARRIVED, 'arrived_at');
    }

    public function start(Request $request, Ride $ride): JsonResponse
    {
        return $this->advance($request, $ride, Ride::ARRIVED, Ride::IN_PROGRESS, 'started_at');
    }

    public function complete(Request $request, Ride $ride): JsonResponse
    {
        $response = $this->advance($request, $ride, Ride::IN_PROGRESS, Ride::COMPLETED, 'completed_at');
        $ride->refresh();
        // Wallet rides: ask Teryaq Bank for the payment now that the fare is final.
        // If the bank can't be reached the rider pays the driver cash.
        if ($ride->payment_method === 'teryaq_pay' && $ride->payment_status === null) {
            if (! app(TeryaqBank::class)->requestPayment($ride)) {
                $ride->update(['payment_status' => 'failed']);
            }

            return response()->json(['ride' => $ride->refresh()->toDriverJson($this->ownRide($request, $ride))]);
        }

        return $response;
    }

    /** The driver drops the ride before the trip starts; it goes back to the queue. */
    public function release(Request $request, Ride $ride): JsonResponse
    {
        $driver = $this->ownRide($request, $ride);
        if (! in_array($ride->status, [Ride::ACCEPTED, Ride::ARRIVED], true)) {
            abort(409, 'ما فيك تترك رحلة بلشت.');
        }
        $ride->update([
            'status' => Ride::REQUESTED,
            'driver_id' => null,
            'accepted_at' => null,
            'arrived_at' => null,
            // Give other drivers the full window to pick it up.
            'created_at' => now(),
        ]);

        return response()->json(['ride' => null]);
    }

    private function advance(Request $request, Ride $ride, string $from, string $to, string $stamp): JsonResponse
    {
        $driver = $this->ownRide($request, $ride);
        if ($ride->status !== $from) {
            abort(409, 'حالة الرحلة تغيّرت. حدّث الصفحة.');
        }
        $ride->update(['status' => $to, $stamp => now()]);

        return $this->rideResponse($ride, $driver);
    }

    private function rideResponse(Ride $ride, Driver $driver): JsonResponse
    {
        return response()->json(['ride' => $ride->refresh()->load('rider')->toDriverJson($driver)]);
    }

    private function ownRide(Request $request, Ride $ride): Driver
    {
        $driver = $this->approvedDriver($request);
        abort_unless((int) $ride->driver_id === $driver->id, 404);

        return $driver;
    }

    private function approvedDriver(Request $request): Driver
    {
        $driver = $this->driverOf($request);
        if (! $driver) {
            abort(403, 'سجّل كسائق أولاً.');
        }
        if (! $driver->isApproved()) {
            abort(403, 'حسابك كسائق لسا قيد المراجعة.');
        }

        return $driver;
    }

    /** Always read fresh: approval and status change outside this request. */
    private function driverOf(Request $request): ?Driver
    {
        return Driver::where('user_id', $request->user()->id)->first();
    }

    private function fix(array $data): array
    {
        return ['lat' => $data['lat'], 'lng' => $data['lng'], 'location_updated_at' => now()];
    }

    private function present(?Driver $driver): ?array
    {
        if (! $driver) {
            return null;
        }

        return [
            'status' => $driver->status,
            'company' => $driver->company,
            'vehicle_make' => $driver->vehicle_make,
            'vehicle_model' => $driver->vehicle_model,
            'vehicle_color' => $driver->vehicle_color,
            'plate_number' => $driver->plate_number,
            'is_online' => $driver->is_online,
            'rating' => $driver->ratingSummary(),
        ];
    }
}
