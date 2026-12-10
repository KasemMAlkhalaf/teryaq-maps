<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;

class TransitStop extends Model
{
    protected $fillable = ['name', 'city', 'lat', 'lng'];

    protected function casts(): array
    {
        return ['lat' => 'float', 'lng' => 'float'];
    }

    public function lines(): BelongsToMany
    {
        return $this->belongsToMany(TransitLine::class, 'transit_line_stops', 'stop_id', 'line_id')
            ->withPivot(['position', 'minutes_from_start']);
    }
}
