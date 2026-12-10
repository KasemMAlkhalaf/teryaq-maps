<?php

namespace App\Http\Requests;

use App\Support\SyrianPhone;
use Illuminate\Foundation\Http\FormRequest;

class RegisterRequest extends FormRequest
{
    protected function prepareForValidation(): void
    {
        // Keep the raw input when it can't be normalized so the format rule
        // reports it, instead of a misleading "required" error.
        $this->merge([
            'phone' => SyrianPhone::normalize($this->input('phone')) ?? $this->input('phone'),
            'name' => is_string($this->input('name')) ? trim($this->input('name')) : $this->input('name'),
        ]);
    }

    /** @return array<string, mixed> */
    public function rules(): array
    {
        return [
            'name' => ['required', 'string', 'min:2', 'max:100'],
            'phone' => ['required', 'string', 'regex:'.SyrianPhone::PATTERN, 'unique:users,phone'],
            // At least one letter (any script, incl. Arabic) and one digit.
            'password' => ['required', 'string', 'min:8', 'max:100', 'regex:/^(?=.*\pL)(?=.*\d).+$/u'],
        ];
    }

    /** @return array<string, string> */
    public function messages(): array
    {
        return [
            'name.required' => 'الاسم مطلوب.',
            'name.min' => 'الاسم قصير جدًا.',
            'name.max' => 'الاسم طويل جدًا.',
            'phone.required' => 'رقم الهاتف مطلوب.',
            'phone.regex' => 'أدخل رقم موبايل سوري صحيح، مثل 0912345678.',
            'phone.unique' => 'يوجد حساب مسجّل بهذا الرقم.',
            'password.required' => 'كلمة المرور مطلوبة.',
            'password.min' => 'كلمة المرور يجب أن تكون 8 أحرف على الأقل.',
            'password.max' => 'كلمة المرور طويلة جدًا.',
            'password.regex' => 'كلمة المرور يجب أن تحتوي على أحرف وأرقام معًا.',
        ];
    }
}
