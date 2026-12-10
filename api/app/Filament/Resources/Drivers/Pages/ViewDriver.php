<?php

namespace App\Filament\Resources\Drivers\Pages;

use App\Filament\Resources\Drivers\DriverResource;
use Filament\Actions\EditAction;
use Filament\Resources\Pages\ViewRecord;

class ViewDriver extends ViewRecord
{
    protected static string $resource = DriverResource::class;

    public function getTitle(): string
    {
        return $this->record->user->name;
    }

    protected function getHeaderActions(): array
    {
        return [
            DriverResource::approveAction(),
            DriverResource::suspendAction(),
            EditAction::make(),
        ];
    }
}
