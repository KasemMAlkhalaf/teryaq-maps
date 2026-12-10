<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class TransitLineStop extends Model
{
    protected $fillable = ['line_id', 'stop_id', 'position', 'minutes_from_start'];

    public function line(): BelongsTo
    {
        return $this->belongsTo(TransitLine::class, 'line_id');
    }

    public function stop(): BelongsTo
    {
        return $this->belongsTo(TransitStop::class, 'stop_id');
    }
}
