<?php

namespace App\Filament\Resources\TransitStops\Pages;

use App\Filament\Resources\TransitStops\TransitStopResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ManageRecords;

class ManageTransitStops extends ManageRecords
{
    protected static string $resource = TransitStopResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('موقف جديد')];
    }
}
