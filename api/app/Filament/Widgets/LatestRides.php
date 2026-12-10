<?php

namespace App\Filament\Widgets;

use App\Filament\Resources\Rides\RideResource;
use App\Models\Ride;
use Filament\Actions\ViewAction;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Filament\Widgets\TableWidget;

class LatestRides extends TableWidget
{
    protected static ?int $sort = 4;

    protected int|string|array $columnSpan = 'full';

    public function table(Table $table): Table
    {
        return $table
            ->heading('آخر الرحلات')
            ->query(Ride::query()->with(['rider', 'driver.user'])->latest('id')->limit(8))
            ->paginated(false)
            ->poll('15s')
            ->columns([
                TextColumn::make('id')->label('#'),
                RideResource::statusColumn(),
                TextColumn::make('rider.name')->label('الراكب'),
                TextColumn::make('driver.user.name')->label('السائق')->placeholder('—'),
                TextColumn::make('pickup_label')
                    ->label('من ← إلى')
                    ->formatStateUsing(fn (Ride $r): string => "{$r->pickup_label} ← {$r->dropoff_label}")
                    ->limit(35),
                TextColumn::make('fare')->label('الأجرة')->numeric()->suffix(' ل.س'),
                TextColumn::make('created_at')->label('الوقت')->since(),
            ])
            ->recordActions([
                ViewAction::make()->url(fn (Ride $r): string => RideResource::getUrl('view', ['record' => $r])),
            ])
            ->emptyStateHeading('ما في رحلات لسا');
    }
}
