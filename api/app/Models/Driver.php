<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

#[Fillable(['company', 'vehicle_make', 'vehicle_model', 'vehicle_color', 'plate_number'])]
class Driver extends Model
{
    use HasFactory;

    public const PENDING = 'pending';

    public const APPROVED = 'approved';

    public const SUSPENDED = 'suspended';

    public const STATUS_LABELS = [
        self::PENDING => 'بانتظار الموافقة',
        self::APPROVED => 'معتمد',
        self::SUSPENDED => 'موقوف',
    ];

    protected function casts(): array
    {
        return [
            'approved_at' => 'datetime',
            'is_online' => 'boolean',
            'lat' => 'float',
            'lng' => 'float',
            'location_updated_at' => 'datetime',
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function rides(): HasMany
    {
        return $this->hasMany(Ride::class);
    }

    public function approve(): void
    {
        $this->forceFill(['status' => self::APPROVED, 'approved_at' => now()])->save();
    }

    /** Takes the driver off the road; a ride they hold goes back to the queue. */
    public function suspend(): void
    {
        $this->forceFill(['status' => self::SUSPENDED, 'is_online' => false])->save();
        $ride = $this->currentRide();
        if ($ride && $ride->status !== Ride::IN_PROGRESS) {
            $ride->update([
                'status' => Ride::REQUESTED,
                'driver_id' => null,
                'accepted_at' => null,
                'arrived_at' => null,
                'created_at' => now(),
            ]);
        }
    }

    /** Online and sending a recent location. */
    public function isLive(): bool
    {
        return $this->is_online
            && $this->location_updated_at?->gt(now()->subSeconds(config('taxi.driver_location_ttl_seconds')));
    }

    public function isApproved(): bool
    {
        return $this->status === self::APPROVED;
    }

    /** Online with a recent GPS fix. */
    public function isAvailable(): bool
    {
        return $this->isApproved() && $this->isLive();
    }

    public function currentRide(): ?Ride
    {
        return $this->rides()->whereIn('status', Ride::DRIVER_ACTIVE)->latest('id')->first();
    }

    /** @return array{average: float|null, count: int} */
    public function ratingSummary(): array
    {
        $row = $this->rides()->whereNotNull('rating')
            ->selectRaw('avg(rating) as average, count(*) as count')->first();

        return [
            'average' => $row->count ? round((float) $row->average, 1) : null,
            'count' => (int) $row->count,
        ];
    }
}
