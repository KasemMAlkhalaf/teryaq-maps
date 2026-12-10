<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Str;

class TransitVehicle extends Model
{
    /** A position older than this is not shown or used for arrivals. */
    public const LIVE_SECONDS = 180;

    protected $fillable = ['line_id', 'plate_number', 'type', 'capacity', 'is_active'];

    protected $hidden = ['tracker_token_hash'];

    protected function casts(): array
    {
        return [
            'lat' => 'float',
            'lng' => 'float',
            'speed_kmh' => 'float',
            'location_updated_at' => 'datetime',
            'is_active' => 'boolean',
        ];
    }

    public function line(): BelongsTo
    {
        return $this->belongsTo(TransitLine::class, 'line_id');
    }

    public function isLive(): bool
    {
        return $this->is_active
            && $this->lat !== null
            && $this->location_updated_at?->gt(now()->subSeconds(self::LIVE_SECONDS));
    }

    public function scopeLive($query)
    {
        return $query->where('is_active', true)
            ->whereNotNull('lat')
            ->where('location_updated_at', '>', now()->subSeconds(self::LIVE_SECONDS));
    }

    /**
     * New code for the phone that tracks this vehicle. Only its hash is kept,
     * so the code is shown once; issuing a new one disables the old phone.
     */
    public function issueTrackerCode(): string
    {
        // No 0/O/1/I so drivers don't mistype it.
        $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
        $code = '';
        for ($i = 0; $i < 8; $i++) {
            $code .= $alphabet[random_int(0, strlen($alphabet) - 1)];
        }
        $this->forceFill(['tracker_token_hash' => static::hashCode($code)])->save();

        return substr($code, 0, 4).'-'.substr($code, 4);
    }

    public static function hashCode(string $code): string
    {
        return hash('sha256', Str::upper(preg_replace('/[^A-Za-z0-9]/', '', $code)));
    }

    public static function findByTrackerCode(?string $code): ?self
    {
        if (! $code) {
            return null;
        }

        return static::where('tracker_token_hash', static::hashCode($code))->first();
    }
}
