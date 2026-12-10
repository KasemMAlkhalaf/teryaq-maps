<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\Cache;

/**
 * Key/value settings edited from the admin panel. Reads fall back to
 * config files, so a fresh install works with no rows.
 */
class Setting extends Model
{
    protected $primaryKey = 'key';

    protected $keyType = 'string';

    public $incrementing = false;

    protected $fillable = ['key', 'value'];

    protected function casts(): array
    {
        return ['value' => 'json'];
    }

    public static function get(string $key, mixed $default = null): mixed
    {
        $all = Cache::rememberForever('settings', fn () => static::query()->pluck('value', 'key')->all());

        return array_key_exists($key, $all) ? $all[$key] : $default;
    }

    public static function put(string $key, mixed $value): void
    {
        static::updateOrCreate(['key' => $key], ['value' => $value]);
        Cache::forget('settings');
    }

    /** A taxi setting: saved value over config/taxi.php. */
    public static function taxi(string $key): mixed
    {
        return static::get("taxi.$key", config("taxi.$key"));
    }

    /** Taxi tariff: saved values over config/taxi.php. */
    public static function fare(): array
    {
        $config = config('taxi.fare');

        return array_merge($config, array_intersect_key(
            (array) static::get('taxi.fare', []),
            $config,
        ));
    }
}
