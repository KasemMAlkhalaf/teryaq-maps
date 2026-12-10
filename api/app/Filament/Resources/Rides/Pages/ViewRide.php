<?php

namespace App\Filament\Resources\Rides\Pages;

use App\Filament\Resources\Rides\RideResource;
use Filament\Resources\Pages\ViewRecord;

class ViewRide extends ViewRecord
{
    protected static string $resource = RideResource::class;

    public function getTitle(): string
    {
        return 'الرحلة #'.$this->record->id;
    }

    protected function getHeaderActions(): array
    {
        return [RideResource::cancelAction()];
    }
}
