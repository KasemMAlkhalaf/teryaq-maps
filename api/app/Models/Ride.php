<?php

namespace App\Models;

use App\Services\Payments\TeryaqBank;
use App\Support\Geo;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Ride extends Model
{
    use HasFactory;

    public const REQUESTED = 'requested';

    public const ACCEPTED = 'accepted';

    public const ARRIVED = 'arrived';

    public const IN_PROGRESS = 'in_progress';

    public const COMPLETED = 'completed';

    public const CANCELLED = 'cancelled';

    public const STATUS_LABELS = [
        self::REQUESTED => 'بانتظار سائق',
        self::ACCEPTED => 'السائق بالطريق',
        self::ARRIVED => 'السائق وصل',
        self::IN_PROGRESS => 'بالرحلة',
        self::COMPLETED => 'مكتملة',
        self::CANCELLED => 'ملغاة',
    ];

    public const STATUS_COLORS = [
        self::REQUESTED => 'warning',
        self::ACCEPTED => 'info',
        self::ARRIVED => 'info',
        self::IN_PROGRESS => 'primary',
        self::COMPLETED => 'success',
        self::CANCELLED => 'gray',
    ];

    public const CANCELLED_BY_LABELS = [
        'rider' => 'الراكب',
        'timeout' => 'ما قبلها حدا',
        'admin' => 'الإدارة',
    ];

    /** Statuses in which the rider has a ride going on. */
    public const ACTIVE = [self::REQUESTED, self::ACCEPTED, self::ARRIVED, self::IN_PROGRESS];

    /** Statuses in which a driver is busy with the ride. */
    public const DRIVER_ACTIVE = [self::ACCEPTED, self::ARRIVED, self::IN_PROGRESS];

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return [
            'pickup_lat' => 'float',
            'pickup_lng' => 'float',
            'dropoff_lat' => 'float',
            'dropoff_lng' => 'float',
            'accepted_at' => 'datetime',
            'arrived_at' => 'datetime',
            'started_at' => 'datetime',
            'completed_at' => 'datetime',
            'cancelled_at' => 'datetime',
        ];
    }

    public function rider(): BelongsTo
    {
        return $this->belongsTo(User::class, 'rider_id');
    }

    public function driver(): BelongsTo
    {
        return $this->belongsTo(Driver::class);
    }

    public function isActive(): bool
    {
        return in_array($this->status, self::ACTIVE, true);
    }

    /** Support stops a ride (wrong request, dispute, emergency). */
    public function cancelByAdmin(): void
    {
        $this->update([
            'status' => self::CANCELLED,
            'cancelled_at' => now(),
            'cancelled_by' => 'admin',
        ]);
    }

    /** Cancels requests that no driver picked up in time. */
    public static function expireStale(): void
    {
        static::where('status', self::REQUESTED)
            ->where('created_at', '<', now()->subMinutes((int) Setting::taxi('request_ttl_minutes')))
            ->update([
                'status' => self::CANCELLED,
                'cancelled_at' => now(),
                'cancelled_by' => 'timeout',
            ]);
    }

    /** What the rider sees: the driver's contact appears once they accept. */
    public function toRiderJson(): array
    {
        $json = $this->baseJson();
        $driver = $this->driver;

        if ($driver && $this->status !== self::CANCELLED) {
            $live = in_array($this->status, self::DRIVER_ACTIVE, true) && $driver->lat !== null;
            $json['driver'] = [
                'name' => $driver->user->name,
                'phone' => $driver->user->phone,
                'company' => $driver->company,
                'vehicle' => [
                    'make' => $driver->vehicle_make,
                    'model' => $driver->vehicle_model,
                    'color' => $driver->vehicle_color,
                    'plate' => $driver->plate_number,
                ],
                'rating' => $driver->ratingSummary(),
                'location' => $live ? ['lat' => $driver->lat, 'lng' => $driver->lng] : null,
            ];
            if ($live && $this->status === self::ACCEPTED) {
                $json['driver_eta_s'] = Geo::cityEta(Geo::distance(
                    $driver->lat, $driver->lng, $this->pickup_lat, $this->pickup_lng,
                ));
            }
        }

        return $json;
    }

    /** What a driver sees: the rider's contact only after accepting. */
    public function toDriverJson(Driver $driver): array
    {
        $json = $this->baseJson();
        if ($driver->lat !== null) {
            $json['distance_to_pickup_m'] = (int) round(Geo::distance(
                $driver->lat, $driver->lng, $this->pickup_lat, $this->pickup_lng,
            ));
        }
        if ((int) $this->driver_id === $driver->id) {
            $json['rider'] = ['name' => $this->rider->name, 'phone' => $this->rider->phone];
        }

        return $json;
    }

    public const PAYMENT_LABELS = [
        'cash' => 'نقداً للسائق',
        'pending' => 'بانتظار الدفع من ترياق بنك',
        'paid' => 'مدفوعة من ترياق بنك',
        'failed' => 'لم تُدفع من المحفظة: الدفع نقداً',
    ];

    /** How the ride is paid; the rider's app gets the bank link while it's unpaid. */
    private function paymentJson(): array
    {
        $method = $this->payment_method ?? 'cash';
        $status = $method === 'cash' ? 'cash' : ($this->payment_status ?? 'pending');

        return [
            'method' => $method,
            'status' => $status,
            'label' => self::PAYMENT_LABELS[$status] ?? $status,
            'link' => $status === 'pending' && $this->payment_reference
                ? TeryaqBank::payload($this->payment_reference)
                : null,
        ];
    }

    private function baseJson(): array
    {
        return [
            'id' => $this->id,
            'status' => $this->status,
            'pickup' => ['lat' => $this->pickup_lat, 'lng' => $this->pickup_lng, 'label' => $this->pickup_label],
            'dropoff' => ['lat' => $this->dropoff_lat, 'lng' => $this->dropoff_lng, 'label' => $this->dropoff_label],
            'distance_m' => $this->distance_m,
            'duration_s' => $this->duration_s,
            'fare' => $this->fare,
            'currency' => config('taxi.fare.currency'),
            'payment' => $this->paymentJson(),
            'rating' => $this->rating,
            'cancelled_by' => $this->cancelled_by,
            'created_at' => $this->created_at?->toIso8601String(),
        ];
    }
}
