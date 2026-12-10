<?php

namespace App\Filament\Resources\TransitLines\Pages;

use App\Filament\Resources\TransitLines\TransitLineResource;
use Filament\Actions\DeleteAction;
use Filament\Resources\Pages\EditRecord;

class EditTransitLine extends EditRecord
{
    protected static string $resource = TransitLineResource::class;

    protected function getHeaderActions(): array
    {
        return [DeleteAction::make()];
    }
}
