<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;

class TransitLine extends Model
{
    public const MICROBUS = 'microbus';

    public const CITY_BUS = 'city_bus';

    public const INTERCITY = 'intercity';

    public const TYPE_LABELS = [
        self::MICROBUS => 'سرفيس',
        self::CITY_BUS => 'باص داخلي',
        self::INTERCITY => 'بين المحافظات',
    ];

    protected $fillable = ['name', 'code', 'type', 'operator', 'color', 'fare', 'is_active', 'shape', 'source'];

    protected function casts(): array
    {
        return ['is_active' => 'boolean', 'fare' => 'integer', 'shape' => 'array'];
    }

    /** Stops in travel order. */
    public function stops(): BelongsToMany
    {
        return $this->belongsToMany(TransitStop::class, 'transit_line_stops', 'line_id', 'stop_id')
            ->withPivot(['position', 'minutes_from_start'])
            ->orderByPivot('position');
    }

    /** The ordered rows themselves, for editing in the admin panel. */
    public function lineStops(): HasMany
    {
        return $this->hasMany(TransitLineStop::class, 'line_id')->orderBy('position');
    }

    public function vehicles(): HasMany
    {
        return $this->hasMany(TransitVehicle::class, 'line_id');
    }

    public function departures(): HasMany
    {
        return $this->hasMany(TransitDeparture::class, 'line_id')->orderBy('departs_at');
    }

    /** Data from OpenStreetMap or entered by staff, as opposed to an unchecked guess. */
    public function isVerified(): bool
    {
        return $this->source !== 'تقريبي';
    }

    /**
     * The street path between two stops of this line (inclusive), falling
     * back to straight lines between stops when there's no shape.
     *
     * @return list<array{0: float, 1: float}>
     */
    public function pathBetween(TransitStop $from, TransitStop $to): array
    {
        $stops = $this->stops->values();
        $i = $stops->search(fn ($s) => $s->id === $from->id);
        $j = $stops->search(fn ($s) => $s->id === $to->id);
        $straight = $stops->slice($i, $j - $i + 1)->map(fn ($s) => [$s->lat, $s->lng])->values()->all();
        $shape = $this->shape;
        if (! $shape || count($shape) < 2) {
            return $straight;
        }
        $a = $this->nearestIndex($shape, $from->lat, $from->lng, 0);
        $b = $this->nearestIndex($shape, $to->lat, $to->lng, $a);
        if ($b <= $a) {
            return $straight;
        }

        return array_merge(
            [[$from->lat, $from->lng]],
            array_slice($shape, $a, $b - $a + 1),
            [[$to->lat, $to->lng]],
        );
    }

    private function nearestIndex(array $shape, float $lat, float $lng, int $from): int
    {
        $best = $from;
        $bestD = INF;
        $cos = cos(deg2rad($lat));
        for ($k = $from; $k < count($shape); $k++) {
            $d = (($shape[$k][0] - $lat) ** 2) + ((($shape[$k][1] - $lng) * $cos) ** 2);
            if ($d < $bestD) {
                $bestD = $d;
                $best = $k;
            }
        }

        return $best;
    }

    public function summary(): array
    {
        return [
            'id' => $this->id,
            'name' => $this->name,
            'code' => $this->code,
            'type' => $this->type,
            'type_label' => self::TYPE_LABELS[$this->type] ?? $this->type,
            'operator' => $this->operator,
            'color' => $this->color,
            'fare' => $this->fare,
        ];
    }
}
