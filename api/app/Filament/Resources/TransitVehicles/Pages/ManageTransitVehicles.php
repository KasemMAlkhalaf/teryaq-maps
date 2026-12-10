<?php

namespace App\Filament\Resources\TransitVehicles\Pages;

use App\Filament\Resources\TransitVehicles\TransitVehicleResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ManageRecords;

class ManageTransitVehicles extends ManageRecords
{
    protected static string $resource = TransitVehicleResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('مركبة جديدة')];
    }
}
