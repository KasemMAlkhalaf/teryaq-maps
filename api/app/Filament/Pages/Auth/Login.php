<?php

namespace App\Filament\Pages\Auth;

use App\Support\SyrianPhone;
use Filament\Auth\Pages\Login as BaseLogin;
use Filament\Forms\Components\TextInput;
use Filament\Schemas\Components\Component;
use Illuminate\Validation\ValidationException;
use SensitiveParameter;

/** Staff sign in with the same phone + password as in the app. */
class Login extends BaseLogin
{
    protected function getEmailFormComponent(): Component
    {
        return TextInput::make('phone')
            ->label('رقم الموبايل')
            ->placeholder('09xxxxxxxx')
            ->tel()
            ->required()
            ->autocomplete('tel')
            ->autofocus()
            ->extraInputAttributes(['dir' => 'ltr']);
    }

    protected function getCredentialsFromFormData(#[SensitiveParameter] array $data): array
    {
        return [
            'phone' => SyrianPhone::normalize($data['phone']) ?? $data['phone'],
            'password' => $data['password'],
        ];
    }

    protected function throwFailureValidationException(): never
    {
        throw ValidationException::withMessages([
            'data.phone' => 'الرقم أو كلمة المرور غير صحيحة، أو الحساب ما إلو صلاحية إدارة.',
        ]);
    }
}
