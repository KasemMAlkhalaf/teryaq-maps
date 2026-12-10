<?php

namespace App\Filament\Resources\Users\Pages;

use App\Filament\Resources\Users\UserResource;
use Filament\Resources\Pages\CreateRecord;
use Illuminate\Database\Eloquent\Model;

class CreateUser extends CreateRecord
{
    protected static string $resource = UserResource::class;

    protected function handleRecordCreation(array $data): Model
    {
        // is_admin isn't mass-assignable on purpose; set it explicitly here.
        $isAdmin = (bool) ($data['is_admin'] ?? false);
        unset($data['is_admin']);
        $user = static::getModel()::create($data);
        $user->forceFill(['is_admin' => $isAdmin])->save();

        return $user;
    }
}
