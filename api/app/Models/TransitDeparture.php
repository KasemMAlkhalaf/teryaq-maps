<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class TransitDeparture extends Model
{
    public const DAY_LABELS = [
        0 => 'الأحد', 1 => 'الاثنين', 2 => 'الثلاثاء', 3 => 'الأربعاء',
        4 => 'الخميس', 5 => 'الجمعة', 6 => 'السبت',
    ];

    protected $fillable = ['line_id', 'departs_at', 'days', 'price', 'seats'];

    protected function casts(): array
    {
        return ['days' => 'array'];
    }

    public function line(): BelongsTo
    {
        return $this->belongsTo(TransitLine::class, 'line_id');
    }

    /** Runs on this day of week (0 = Sunday)? */
    public function runsOn(int $dayOfWeek): bool
    {
        return empty($this->days) || in_array($dayOfWeek, array_map('intval', $this->days), true);
    }
}
