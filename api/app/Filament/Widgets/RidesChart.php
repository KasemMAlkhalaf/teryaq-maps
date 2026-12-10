<?php

namespace App\Filament\Widgets;

use App\Models\Ride;
use Filament\Widgets\ChartWidget;

/** Rides per day over the last two weeks: completed vs. cancelled. */
class RidesChart extends ChartWidget
{
    protected static ?int $sort = 2;

    protected ?string $heading = 'الرحلات آخر 14 يوم';

    protected int|string|array $columnSpan = 'full';

    protected ?string $maxHeight = '260px';

    protected function getData(): array
    {
        $days = collect(range(13, 0))->map(fn (int $d) => now()->subDays($d)->toDateString());
        $rides = Ride::where('created_at', '>=', now()->subDays(13)->startOfDay())
            ->get(['created_at', 'status'])
            ->groupBy(fn (Ride $r) => $r->created_at->toDateString());

        $count = fn (string $status) => $days
            ->map(fn (string $day) => ($rides[$day] ?? collect())->where('status', $status)->count())
            ->all();

        return [
            'datasets' => [
                [
                    'label' => 'مكتملة',
                    'data' => $count(Ride::COMPLETED),
                    'borderColor' => '#0B7A6E',
                    'backgroundColor' => 'rgba(11, 122, 110, 0.15)',
                    'fill' => true,
                    'tension' => 0.3,
                ],
                [
                    'label' => 'ملغاة',
                    'data' => $count(Ride::CANCELLED),
                    'borderColor' => '#9CA3AF',
                    'backgroundColor' => 'rgba(156, 163, 175, 0.1)',
                    'fill' => true,
                    'tension' => 0.3,
                ],
            ],
            'labels' => $days->map(fn (string $d) => substr($d, 5))->all(),
        ];
    }

    protected function getType(): string
    {
        return 'line';
    }

    protected function getOptions(): array
    {
        return [
            'scales' => ['y' => ['beginAtZero' => true, 'ticks' => ['precision' => 0]]],
        ];
    }
}
