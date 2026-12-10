<?php

namespace App\Support;

/**
 * Syrian mobile numbers: 9 followed by 8 digits after the country code.
 * Accepts the ways people type them — 0912345678, 912345678, +963912345678,
 * 00963912345678, with spaces/dashes, and Arabic-Indic digits — and
 * normalizes to E.164 (+963912345678).
 */
final class SyrianPhone
{
    public const PATTERN = '/^\+9639\d{8}$/';

    public static function normalize(?string $input): ?string
    {
        if ($input === null) {
            return null;
        }

        $digits = strtr($input, [
            '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4',
            '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
        ]);
        $digits = preg_replace('/[\s\-().]/u', '', $digits);

        if (preg_match('/^(?:\+|00)?963(9\d{8})$/', $digits, $m)
            || preg_match('/^0?(9\d{8})$/', $digits, $m)) {
            return '+963'.$m[1];
        }

        return null;
    }

    /** +963912345678 -> "0912 345 678", the way Syrians read numbers. */
    public static function format(?string $e164): string
    {
        if ($e164 === null || ! preg_match('/^\+963(9\d{2})(\d{3})(\d{3})$/', $e164, $m)) {
            return (string) $e164;
        }

        return "0{$m[1]} {$m[2]} {$m[3]}";
    }

    /**
     * [format] wrapped in a left-to-right isolate, so Arabic (RTL) pages
     * don't flip the digit groups into "678 345 0912".
     */
    public static function display(?string $e164): string
    {
        return "\u{2066}".self::format($e164)."\u{2069}";
    }

    /**
     * Digits to look for when staff search by phone: "0947 36" -> "94736",
     * which matches the stored "+96394736...".
     */
    public static function searchDigits(string $search): string
    {
        $digits = preg_replace('/\D/', '', strtr($search, [
            '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4',
            '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
        ]));

        return ltrim(preg_replace('/^(00)?963/', '', $digits), '0');
    }
}
