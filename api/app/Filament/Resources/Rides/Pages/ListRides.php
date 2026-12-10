<?php

namespace App\Filament\Resources\Rides\Pages;

use App\Filament\Resources\Rides\RideResource;
use App\Models\Ride;
use Filament\Resources\Pages\ListRecords;
use Filament\Schemas\Components\Tabs\Tab;
use Illuminate\Database\Eloquent\Builder;

class ListRides extends ListRecords
{
    protected static string $resource = RideResource::class;

    public function getTabs(): array
    {
        return [
            'all' => Tab::make('الكل'),
            'active' => Tab::make('الجارية')
                ->badge(Ride::whereIn('status', Ride::ACTIVE)->count() ?: null)
                ->modifyQueryUsing(fn (Builder $query) => $query->whereIn('status', Ride::ACTIVE)),
            'completed' => Tab::make('المكتملة')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('status', Ride::COMPLETED)),
            'cancelled' => Tab::make('الملغاة')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('status', Ride::CANCELLED)),
        ];
    }
}
