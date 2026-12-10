<?php

namespace App\Filament\Resources\Drivers\Pages;

use App\Filament\Resources\Drivers\DriverResource;
use App\Models\Driver;
use Filament\Resources\Pages\ListRecords;
use Filament\Schemas\Components\Tabs\Tab;
use Illuminate\Database\Eloquent\Builder;

class ListDrivers extends ListRecords
{
    protected static string $resource = DriverResource::class;

    public function getTabs(): array
    {
        return [
            'all' => Tab::make('الكل'),
            'pending' => Tab::make('بانتظار الموافقة')
                ->badge(Driver::where('status', Driver::PENDING)->count() ?: null)
                ->badgeColor('warning')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('status', Driver::PENDING)),
            'approved' => Tab::make('المعتمدون')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('status', Driver::APPROVED)),
            'suspended' => Tab::make('الموقوفون')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('status', Driver::SUSPENDED)),
        ];
    }
}
