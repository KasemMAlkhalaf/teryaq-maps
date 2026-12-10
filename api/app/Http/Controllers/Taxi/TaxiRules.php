<?php

namespace App\Http\Controllers\Taxi;

/** Shared validation for coordinates inside Syria. */
final class TaxiRules
{
    // Syria's bounding box, with a little margin.
    private const LAT = 'between:32.2,37.4';

    private const LNG = 'between:35.6,42.5';

    public static function point(string $prefix = ''): array
    {
        return [
            "{$prefix}lat" => ['required', 'numeric', self::LAT],
            "{$prefix}lng" => ['required', 'numeric', self::LNG],
        ];
    }

    public static function trip(bool $labels = false): array
    {
        $rules = [
            'pickup' => ['required', 'array'],
            'dropoff' => ['required', 'array'],
            ...self::point('pickup.'),
            ...self::point('dropoff.'),
        ];
        if ($labels) {
            $rules['pickup.label'] = ['required', 'string', 'max:200'];
            $rules['dropoff.label'] = ['required', 'string', 'max:200'];
        }

        return $rules;
    }

    public static function messages(): array
    {
        return [
            '*.required' => 'حدد نقطة الانطلاق والوجهة.',
            '*.*.required' => 'حدد نقطة الانطلاق والوجهة.',
            'pickup.lat.between' => 'الخدمة متاحة داخل سوريا فقط.',
            'pickup.lng.between' => 'الخدمة متاحة داخل سوريا فقط.',
            'dropoff.lat.between' => 'الخدمة متاحة داخل سوريا فقط.',
            'dropoff.lng.between' => 'الخدمة متاحة داخل سوريا فقط.',
            'lat.between' => 'الخدمة متاحة داخل سوريا فقط.',
            'lng.between' => 'الخدمة متاحة داخل سوريا فقط.',
            'lat.required' => 'موقعك غير معروف.',
            'lng.required' => 'موقعك غير معروف.',
        ];
    }
}
