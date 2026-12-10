<?php

namespace App\Filament\Widgets;

use App\Filament\Resources\Drivers\DriverResource;
use App\Models\Driver;
use App\Support\SyrianPhone;
use Filament\Actions\ViewAction;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Filament\Widgets\TableWidget;

/** Driver applications waiting for a decision, approvable from here. */
class PendingDrivers extends TableWidget
{
    protected static ?int $sort = 3;

    protected int|string|array $columnSpan = 'full';

    public static function canView(): bool
    {
        return Driver::where('status', Driver::PENDING)->exists();
    }

    public function table(Table $table): Table
    {
        return $table
            ->heading('طلبات سائقين بانتظار الموافقة')
            ->query(Driver::query()->with('user')->where('status', Driver::PENDING)->oldest())
            ->paginated(false)
            ->columns([
                TextColumn::make('user.name')->label('الاسم'),
                TextColumn::make('user.phone')->label('الموبايل')->formatStateUsing(fn (?string $state): string => SyrianPhone::display($state)),
                TextColumn::make('vehicle_make')
                    ->label('السيارة')
                    ->formatStateUsing(fn (Driver $r): string => "{$r->vehicle_make} {$r->vehicle_model} · {$r->vehicle_color}"),
                TextColumn::make('plate_number')->label('اللوحة'),
                TextColumn::make('created_at')->label('قدّم')->since(),
            ])
            ->recordActions([
                DriverResource::approveAction(),
                ViewAction::make()->url(fn (Driver $r): string => DriverResource::getUrl('view', ['record' => $r])),
            ]);
    }
}
