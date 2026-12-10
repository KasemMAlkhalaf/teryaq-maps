<?php

namespace App\Filament\Resources\TransitLines\Pages;

use App\Filament\Resources\TransitLines\TransitLineResource;
use Filament\Resources\Pages\CreateRecord;

class CreateTransitLine extends CreateRecord
{
    protected static string $resource = TransitLineResource::class;

    protected function getRedirectUrl(): string
    {
        // Straight to editing, where the timetable lives.
        return $this->getResource()::getUrl('edit', ['record' => $this->record]);
    }
}
