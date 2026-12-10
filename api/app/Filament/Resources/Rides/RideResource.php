<?php

namespace App\Filament\Resources\Rides;

use App\Filament\Resources\Rides\Pages\ListRides;
use App\Filament\Resources\Rides\Pages\ViewRide;
use App\Models\Ride;
use App\Support\SyrianPhone;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\DatePicker;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\Filter;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Every taxi ride. Read-only on purpose; support can only cancel. */
class RideResource extends Resource
{
    protected static ?string $model = Ride::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedMap;

    protected static string|UnitEnum|null $navigationGroup = 'التكسي';

    protected static ?int $navigationSort = 1;

    protected static ?string $modelLabel = 'رحلة';

    protected static ?string $pluralModelLabel = 'الرحلات';

    public static function getNavigationBadge(): ?string
    {
        $active = Ride::whereIn('status', Ride::ACTIVE)->count();

        return $active ? (string) $active : null;
    }

    public static function getNavigationBadgeTooltip(): ?string
    {
        return 'رحلات جارية الآن';
    }

    public static function cancelAction(): Action
    {
        return Action::make('cancel')
            ->label('إلغاء الرحلة')
            ->icon(Heroicon::OutlinedXCircle)
            ->color('danger')
            ->visible(fn (Ride $record): bool => $record->isActive())
            ->requiresConfirmation()
            ->modalHeading('إلغاء الرحلة من الإدارة؟')
            ->modalDescription('الراكب والسائق رح يشوفوا إنو الرحلة انلغت.')
            ->action(function (Ride $record): void {
                $record->cancelByAdmin();
                Notification::make()->title('انلغت الرحلة')->success()->send();
            });
    }

    public static function statusColumn(): TextColumn
    {
        return TextColumn::make('status')
            ->label('الحالة')
            ->badge()
            ->formatStateUsing(fn (string $state): string => Ride::STATUS_LABELS[$state] ?? $state)
            ->color(fn (string $state): string => Ride::STATUS_COLORS[$state] ?? 'gray');
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('id', 'desc')
            ->poll('15s')
            ->columns([
                TextColumn::make('id')->label('#')->sortable(),
                static::statusColumn(),
                TextColumn::make('rider.name')
                    ->label('الراكب')
                    ->description(fn (Ride $r): string => SyrianPhone::display($r->rider?->phone))
                    ->searchable(),
                TextColumn::make('driver.user.name')
                    ->label('السائق')
                    ->placeholder('—')
                    ->searchable(),
                TextColumn::make('pickup_label')
                    ->label('من ← إلى')
                    ->formatStateUsing(fn (Ride $r): string => "{$r->pickup_label} ← {$r->dropoff_label}")
                    ->limit(40)
                    ->searchable(['pickup_label', 'dropoff_label']),
                TextColumn::make('fare')
                    ->label('الأجرة')
                    ->numeric()
                    ->suffix(' ل.س')
                    ->sortable(),
                TextColumn::make('distance_m')
                    ->label('المسافة')
                    ->formatStateUsing(fn (int $state): string => number_format($state / 1000, 1).' كم')
                    ->sortable()
                    ->toggleable(isToggledHiddenByDefault: true),
                TextColumn::make('rating')
                    ->label('التقييم')
                    ->formatStateUsing(fn (?int $state): string => $state ? str_repeat('★', $state) : '')
                    ->color('warning')
                    ->placeholder('—')
                    ->sortable(),
                TextColumn::make('created_at')
                    ->label('الوقت')
                    ->dateTime('Y-m-d H:i')
                    ->since()
                    ->sortable(),
            ])
            ->filters([
                SelectFilter::make('status')
                    ->label('الحالة')
                    ->options(Ride::STATUS_LABELS)
                    ->multiple(),
                Filter::make('active')
                    ->label('الجارية الآن فقط')
                    ->query(fn (Builder $query) => $query->whereIn('status', Ride::ACTIVE))
                    ->toggle(),
                Filter::make('low_rating')
                    ->label('تقييم ضعيف (نجمتين أو أقل)')
                    ->query(fn (Builder $query) => $query->where('rating', '<=', 2))
                    ->toggle(),
                Filter::make('created_at')
                    ->label('التاريخ')
                    ->schema([
                        DatePicker::make('from')->label('من تاريخ'),
                        DatePicker::make('until')->label('إلى تاريخ'),
                    ])
                    ->query(fn (Builder $query, array $data) => $query
                        ->when($data['from'] ?? null, fn ($query, $d) => $query->whereDate('created_at', '>=', $d))
                        ->when($data['until'] ?? null, fn ($query, $d) => $query->whereDate('created_at', '<=', $d))),
            ])
            ->recordActions([
                ViewAction::make(),
                static::cancelAction(),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الرحلة')
                ->columns(3)
                ->schema([
                    TextEntry::make('status')
                        ->label('الحالة')
                        ->badge()
                        ->formatStateUsing(fn (string $state): string => Ride::STATUS_LABELS[$state] ?? $state)
                        ->color(fn (string $state): string => Ride::STATUS_COLORS[$state] ?? 'gray'),
                    TextEntry::make('fare')->label('الأجرة')->numeric()->suffix(' ل.س'),
                    TextEntry::make('distance_m')
                        ->label('المسافة والوقت')
                        ->formatStateUsing(fn (Ride $record): string => number_format($record->distance_m / 1000, 1).' كم · '.ceil($record->duration_s / 60).' د'),
                    TextEntry::make('pickup_label')
                        ->label('من')
                        ->url(fn (Ride $r): string => "https://www.openstreetmap.org/?mlat={$r->pickup_lat}&mlon={$r->pickup_lng}#map=17/{$r->pickup_lat}/{$r->pickup_lng}", true),
                    TextEntry::make('dropoff_label')
                        ->label('إلى')
                        ->url(fn (Ride $r): string => "https://www.openstreetmap.org/?mlat={$r->dropoff_lat}&mlon={$r->dropoff_lng}#map=17/{$r->dropoff_lat}/{$r->dropoff_lng}", true),
                    TextEntry::make('cancelled_by')
                        ->label('ألغاها')
                        ->formatStateUsing(fn (?string $state): string => Ride::CANCELLED_BY_LABELS[$state] ?? '—')
                        ->visible(fn (Ride $r): bool => $r->status === Ride::CANCELLED),
                ]),
            Grid::make(2)->schema([
                Section::make('الراكب')->schema([
                    TextEntry::make('rider.name')->label('الاسم'),
                    TextEntry::make('rider.phone')->label('الموبايل')->formatStateUsing(fn (?string $state): string => SyrianPhone::display($state)),
                ]),
                Section::make('السائق')->schema([
                    TextEntry::make('driver.user.name')->label('الاسم')->placeholder('ما في سائق'),
                    TextEntry::make('driver.user.phone')->label('الموبايل')->placeholder('—')->formatStateUsing(fn (?string $state): string => SyrianPhone::display($state)),
                    TextEntry::make('driver.plate_number')->label('اللوحة')->placeholder('—'),
                ]),
            ]),
            Section::make('التسلسل الزمني')
                ->columns(3)
                ->schema([
                    TextEntry::make('created_at')->label('الطلب')->dateTime('Y-m-d H:i:s'),
                    TextEntry::make('accepted_at')->label('القبول')->dateTime('H:i:s')->placeholder('—'),
                    TextEntry::make('arrived_at')->label('وصول السائق')->dateTime('H:i:s')->placeholder('—'),
                    TextEntry::make('started_at')->label('بداية الرحلة')->dateTime('H:i:s')->placeholder('—'),
                    TextEntry::make('completed_at')->label('النهاية')->dateTime('H:i:s')->placeholder('—'),
                    TextEntry::make('cancelled_at')->label('الإلغاء')->dateTime('H:i:s')->placeholder('—'),
                ]),
            Section::make('التقييم')
                ->visible(fn (Ride $r): bool => $r->rating !== null)
                ->schema([
                    TextEntry::make('rating')
                        ->label('النجوم')
                        ->formatStateUsing(fn (int $state): string => str_repeat('★', $state).str_repeat('☆', 5 - $state))
                        ->color('warning'),
                    TextEntry::make('rating_comment')->label('التعليق')->placeholder('بدون تعليق'),
                ]),
        ]);
    }

    public static function canCreate(): bool
    {
        return false;
    }

    public static function getPages(): array
    {
        return [
            'index' => ListRides::route('/'),
            'view' => ViewRide::route('/{record}'),
        ];
    }
}
