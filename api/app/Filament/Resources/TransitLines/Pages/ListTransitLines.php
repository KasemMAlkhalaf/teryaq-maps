<?php

namespace App\Filament\Resources\TransitLines\Pages;

use App\Filament\Resources\TransitLines\TransitLineResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListTransitLines extends ListRecords
{
    protected static string $resource = TransitLineResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('خط جديد')];
    }
}
