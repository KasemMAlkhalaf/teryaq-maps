<?php

namespace App\Http\Controllers\Transit;

use App\Http\Controllers\Controller;
use App\Http\Controllers\Taxi\TaxiRules;
use App\Models\TransitVehicle;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * The phone (or GPS box) riding in a bus reports its position here. It
 * identifies with the vehicle's tracker code from the admin panel, sent as
 * the X-Vehicle-Code header.
 */
class TrackerController extends Controller
{
    public function show(Request $request): JsonResponse
    {
        return response()->json(['vehicle' => $this->present($this->vehicle($request))]);
    }

    public function location(Request $request): JsonResponse
    {
        $vehicle = $this->vehicle($request);
        $data = $request->validate(TaxiRules::point() + [
            'speed_kmh' => ['nullable', 'numeric', 'between:0,250'],
        ], TaxiRules::messages());

        $vehicle->forceFill([
            'lat' => $data['lat'],
            'lng' => $data['lng'],
            'speed_kmh' => $data['speed_kmh'] ?? null,
            'location_updated_at' => now(),
        ])->save();

        return response()->json(['ok' => true]);
    }

    private function vehicle(Request $request): TransitVehicle
    {
        $vehicle = TransitVehicle::findByTrackerCode($request->header('X-Vehicle-Code'));
        if (! $vehicle) {
            abort(403, 'رمز التتبع غير صحيح. اطلب رمزًا جديدًا من إدارة ترياق.');
        }
        if (! $vehicle->is_active) {
            abort(403, 'هالمركبة موقوفة.');
        }

        return $vehicle->load('line');
    }

    private function present(TransitVehicle $v): array
    {
        return [
            'plate' => $v->plate_number,
            'type' => $v->type,
            'line' => $v->line?->summary(),
        ];
    }
}
