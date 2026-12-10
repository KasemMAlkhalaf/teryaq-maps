<?php

namespace App\Filament\Resources\Users\Pages;

use App\Filament\Resources\Users\UserResource;
use Filament\Resources\Pages\EditRecord;
use Illuminate\Database\Eloquent\Model;

class EditUser extends EditRecord
{
    protected static string $resource = UserResource::class;

    protected function handleRecordUpdate(Model $record, array $data): Model
    {
        // is_admin isn't mass-assignable on purpose; set it explicitly here.
        if (array_key_exists('is_admin', $data) && $record->id !== auth()->id()) {
            $record->forceFill(['is_admin' => (bool) $data['is_admin']]);
        }
        unset($data['is_admin']);
        $record->fill($data)->save();

        return $record;
    }

    protected function getRedirectUrl(): string
    {
        return $this->getResource()::getUrl('view', ['record' => $this->record]);
    }
}
