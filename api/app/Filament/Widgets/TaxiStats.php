<?php

namespace App\Filament\Widgets;

use App\Models\Driver;
use App\Models\Ride;
use App\Models\User;
use Filament\Support\Icons\Heroicon;
use Filament\Widgets\StatsOverviewWidget;
use Filament\Widgets\StatsOverviewWidget\Stat;

/** Headline numbers at the top of the dashboard. */
class TaxiStats extends StatsOverviewWidget
{
    protected static ?int $sort = 1;

    protected ?string $pollingInterval = '30s';

    protected function getStats(): array
    {
        $today = now()->startOfDay();
        $ridesToday = Ride::where('created_at', '>=', $today);
        $completedToday = (clone $ridesToday)->where('status', Ride::COMPLETED);
        $total = (clone $ridesToday)->count();
        $completed = (clone $completedToday)->count();

        $liveDrivers = Driver::where('status', Driver::APPROVED)
            ->where('is_online', true)
            ->where('location_updated_at', '>', now()->subSeconds(config('taxi.driver_location_ttl_seconds')))
            ->count();
        $pending = Driver::where('status', Driver::PENDING)->count();
        $active = Ride::whereIn('status', Ride::ACTIVE)->count();

        $avgRating = Ride::whereNotNull('rating')->where('completed_at', '>=', now()->subDays(30))->avg('rating');
        $newUsers = User::where('created_at', '>=', now()->subDays(7))->count();

        return [
            Stat::make('رحلات اليوم', $total)
                ->description("$completed مكتملة · $active جارية الآن")
                ->descriptionIcon(Heroicon::OutlinedMap)
                ->chart($this->ridesPerDay())
                ->color('primary'),
            Stat::make('أجور اليوم', number_format((int) (clone $completedToday)->sum('fare')).' ل.س')
                ->description('مجموع أجور الرحلات المكتملة')
                ->descriptionIcon(Heroicon::OutlinedBanknotes)
                ->color('success'),
            Stat::make('سائقون متصلون الآن', $liveDrivers)
                ->description($pending ? "$pending طلب سائق بانتظار الموافقة" : 'ما في طلبات سائقين معلّقة')
                ->descriptionIcon($pending ? Heroicon::OutlinedExclamationTriangle : Heroicon::OutlinedCheckCircle)
                ->color($pending ? 'warning' : 'gray'),
            Stat::make('المستخدمون', User::count())
                ->description("+$newUsers هالأسبوع")
                ->descriptionIcon(Heroicon::OutlinedArrowTrendingUp)
                ->color('info'),
            Stat::make('رضا الركاب', $avgRating ? '★ '.number_format($avgRating, 1) : '—')
                ->description('متوسط تقييم آخر 30 يوم')
                ->descriptionIcon(Heroicon::OutlinedStar)
                ->color('warning'),
            Stat::make('سرعة القبول', $this->acceptTime())
                ->description('متوسط الوقت لحتى يقبل سائق الطلب (آخر 7 أيام)')
                ->descriptionIcon(Heroicon::OutlinedClock)
                ->color('gray'),
        ];
    }

    private function acceptTime(): string
    {
        $seconds = Ride::whereNotNull('accepted_at')
            ->where('created_at', '>=', now()->subDays(7))
            ->get(['created_at', 'accepted_at'])
            ->avg(fn (Ride $r) => $r->created_at->diffInSeconds($r->accepted_at));

        if ($seconds === null) {
            return '—';
        }

        return $seconds < 60 ? round($seconds).' ث' : round($seconds / 60, 1).' د';
    }

    /** @return list<int> */
    private function ridesPerDay(): array
    {
        $counts = Ride::where('created_at', '>=', now()->subDays(6)->startOfDay())
            ->get(['created_at'])
            ->countBy(fn (Ride $r) => $r->created_at->toDateString());

        return collect(range(6, 0))
            ->map(fn (int $d) => $counts[now()->subDays($d)->toDateString()] ?? 0)
            ->all();
    }
}
