<?php

namespace App\Filament\Pages;

use App\Models\Driver;
use App\Models\Ride;
use App\Models\TransitVehicle;
use BackedEnum;
use Filament\Pages\Page;
use Filament\Support\Icons\Heroicon;
use Livewire\Attributes\Renderless;
use UnitEnum;

/** Taxis, waiting requests and public-transport vehicles, refreshed every 10 seconds. */
class LiveMap extends Page
{
    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedGlobeAlt;

    protected static string|UnitEnum|null $navigationGroup = 'التكسي';

    protected static ?int $navigationSort = 0;

    protected static ?string $navigationLabel = 'الخريطة المباشرة';

    protected static ?string $title = 'الخريطة المباشرة';

    protected static ?string $slug = 'live-map';

    protected string $view = 'filament.pages.live-map';

    /** Called by the page's script on load and every 10 seconds; no re-render. */
    #[Renderless]
    public function mapData(): array
    {
        Ride::expireStale();
        $busy = Ride::whereIn('status', Ride::DRIVER_ACTIVE)->pluck('status', 'driver_id');

        $drivers = Driver::with('user')
            ->where('status', Driver::APPROVED)
            ->where('is_online', true)
            ->where('location_updated_at', '>', now()->subSeconds(config('taxi.driver_location_ttl_seconds')))
            ->get()
            ->map(fn (Driver $d) => [
                'lat' => $d->lat,
                'lng' => $d->lng,
                'name' => $d->user->name,
                'plate' => $d->plate_number,
                'car' => "{$d->vehicle_make} {$d->vehicle_model}",
                'busy' => isset($busy[$d->id]),
                'ride' => isset($busy[$d->id]) ? Ride::STATUS_LABELS[$busy[$d->id]] : null,
            ])
            ->values();

        $requests = Ride::with('rider')
            ->where('status', Ride::REQUESTED)
            ->get()
            ->map(fn (Ride $r) => [
                'id' => $r->id,
                'lat' => $r->pickup_lat,
                'lng' => $r->pickup_lng,
                'from' => $r->pickup_label,
                'to' => $r->dropoff_label,
                'fare' => number_format($r->fare).' ل.س',
                'rider' => $r->rider->name,
                'waiting' => $r->created_at->diffForHumans(),
            ])
            ->values();

        $buses = TransitVehicle::live()->with('line')->get()->map(fn (TransitVehicle $v) => [
            'lat' => $v->lat,
            'lng' => $v->lng,
            'plate' => $v->plate_number,
            'line' => $v->line?->name ?? 'بدون خط',
            'color' => $v->line?->color ?? '#7c3aed',
        ])->values();

        return [
            'drivers' => $drivers,
            'requests' => $requests,
            'buses' => $buses,
            'updated' => now()->format('H:i:s'),
        ];
    }
}
