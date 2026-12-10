<?php

namespace App\Filament\Resources\Drivers;

use App\Filament\Resources\Drivers\Pages\EditDriver;
use App\Filament\Resources\Drivers\Pages\ListDrivers;
use App\Filament\Resources\Drivers\Pages\ViewDriver;
use App\Filament\Resources\Drivers\RelationManagers\RidesRelationManager;
use App\Models\Driver;
use App\Models\Ride;
use App\Support\SyrianPhone;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\BulkAction;
use Filament\Actions\EditAction;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\TextInput;
use Filament\Infolists\Components\IconEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Collection;
use UnitEnum;

class DriverResource extends Resource
{
    protected static ?string $model = Driver::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedTruck;

    protected static string|UnitEnum|null $navigationGroup = 'التكسي';

    protected static ?int $navigationSort = 2;

    protected static ?string $modelLabel = 'سائق';

    protected static ?string $pluralModelLabel = 'السائقون';

    protected static ?string $recordTitleAttribute = 'plate_number';

    public static function getNavigationBadge(): ?string
    {
        $pending = Driver::where('status', Driver::PENDING)->count();

        return $pending ? (string) $pending : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'warning';
    }

    public static function getNavigationBadgeTooltip(): ?string
    {
        return 'طلبات بانتظار الموافقة';
    }

    /** Totals shown in the table and on the driver page. */
    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()
            ->with('user')
            ->withAvg('rides as rating_avg', 'rating')
            ->withCount(['rides as completed_count' => fn ($query) => $query->where('status', Ride::COMPLETED)])
            ->withSum(['rides as earnings' => fn ($query) => $query->where('status', Ride::COMPLETED)], 'fare');
    }

    public static function approveAction(): Action
    {
        return Action::make('approve')
            ->label('اعتماد')
            ->icon(Heroicon::OutlinedCheckBadge)
            ->color('success')
            ->visible(fn (Driver $record): bool => $record->status !== Driver::APPROVED)
            ->requiresConfirmation()
            ->modalHeading('اعتماد السائق؟')
            ->modalDescription('تأكد إنك شفت الهوية والشهادة وأوراق السيارة قبل الاعتماد.')
            ->action(function (Driver $record): void {
                $record->approve();
                Notification::make()->title("تم اعتماد {$record->user->name}")->success()->send();
            });
    }

    public static function suspendAction(): Action
    {
        return Action::make('suspend')
            ->label('إيقاف')
            ->icon(Heroicon::OutlinedNoSymbol)
            ->color('danger')
            ->visible(fn (Driver $record): bool => $record->status === Driver::APPROVED)
            ->requiresConfirmation()
            ->modalHeading('إيقاف السائق؟')
            ->modalDescription('ما عاد يوصلو طلبات. إذا معو رحلة لسا ما بلشت بترجع للطلبات لسائق تاني.')
            ->action(function (Driver $record): void {
                $record->suspend();
                Notification::make()->title('انوقف السائق')->success()->send();
            });
    }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('السيارة')
                ->columns(2)
                ->schema([
                    TextInput::make('vehicle_make')->label('النوع')->required()->maxLength(50),
                    TextInput::make('vehicle_model')->label('الموديل')->required()->maxLength(50),
                    TextInput::make('vehicle_color')->label('اللون')->required()->maxLength(30),
                    TextInput::make('plate_number')
                        ->label('رقم اللوحة')
                        ->required()
                        ->maxLength(30)
                        ->unique(ignoreRecord: true),
                    TextInput::make('company')
                        ->label('شركة التكسي')
                        ->placeholder('مستقل')
                        ->maxLength(100),
                ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->poll('30s')
            ->columns([
                TextColumn::make('user.name')
                    ->label('السائق')
                    ->description(fn (Driver $r): string => SyrianPhone::display($r->user->phone))
                    ->searchable(query: fn (Builder $query, string $search) => $query->whereHas('user', fn ($u) => $u
                        ->where('name', 'like', "%{$search}%")
                        ->when(SyrianPhone::searchDigits($search), fn ($u, $d) => $u->orWhere('phone', 'like', "%{$d}%")))),
                TextColumn::make('plate_number')
                    ->label('السيارة')
                    ->formatStateUsing(fn (Driver $r): string => "{$r->vehicle_make} {$r->vehicle_model} · {$r->vehicle_color}")
                    ->description(fn (Driver $r): string => $r->plate_number)
                    ->searchable(),
                TextColumn::make('company')->label('الشركة')->placeholder('مستقل')->toggleable(isToggledHiddenByDefault: true),
                TextColumn::make('status')
                    ->label('الحالة')
                    ->badge()
                    ->formatStateUsing(fn (string $state): string => Driver::STATUS_LABELS[$state] ?? $state)
                    ->color(fn (string $state): string => match ($state) {
                        Driver::APPROVED => 'success',
                        Driver::PENDING => 'warning',
                        default => 'danger',
                    }),
                IconColumn::make('live')
                    ->label('متصل')
                    ->state(fn (Driver $r): bool => (bool) $r->isLive())
                    ->boolean(),
                TextColumn::make('rating_avg')
                    ->label('التقييم')
                    ->formatStateUsing(fn ($state): string => $state ? '★ '.number_format((float) $state, 1) : '')
                    ->placeholder('—')
                    ->sortable(),
                TextColumn::make('completed_count')->label('رحلات')->sortable(),
                TextColumn::make('earnings')
                    ->label('الدخل')
                    ->numeric()
                    ->suffix(' ل.س')
                    ->placeholder('0')
                    ->sortable()
                    ->toggleable(),
                TextColumn::make('created_at')
                    ->label('تاريخ الطلب')
                    ->since()
                    ->sortable()
                    ->toggleable(isToggledHiddenByDefault: true),
            ])
            ->filters([
                SelectFilter::make('status')->label('الحالة')->options(Driver::STATUS_LABELS),
                TernaryFilter::make('is_online')->label('الاستقبال مشغّل'),
            ])
            ->recordActions([
                static::approveAction(),
                ActionGroup::make([
                    ViewAction::make(),
                    EditAction::make(),
                    static::suspendAction(),
                ]),
            ])
            ->toolbarActions([
                BulkAction::make('approveSelected')
                    ->label('اعتماد المحددين')
                    ->icon(Heroicon::OutlinedCheckBadge)
                    ->requiresConfirmation()
                    ->action(fn (Collection $records) => $records->each->approve())
                    ->deselectRecordsAfterCompletion(),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('السائق')
                ->columns(3)
                ->schema([
                    TextEntry::make('user.name')->label('الاسم'),
                    TextEntry::make('user.phone')->label('الموبايل')->formatStateUsing(fn (?string $state): string => SyrianPhone::display($state)),
                    TextEntry::make('status')
                        ->label('الحالة')
                        ->badge()
                        ->formatStateUsing(fn (string $state): string => Driver::STATUS_LABELS[$state] ?? $state)
                        ->color(fn (string $state): string => $state === Driver::APPROVED ? 'success' : ($state === Driver::PENDING ? 'warning' : 'danger')),
                    TextEntry::make('company')->label('الشركة')->placeholder('مستقل'),
                    TextEntry::make('created_at')->label('قدّم طلبه')->dateTime('Y-m-d'),
                    TextEntry::make('approved_at')->label('اعتُمد')->dateTime('Y-m-d')->placeholder('—'),
                ]),
            Section::make('السيارة')
                ->columns(4)
                ->schema([
                    TextEntry::make('vehicle_make')->label('النوع'),
                    TextEntry::make('vehicle_model')->label('الموديل'),
                    TextEntry::make('vehicle_color')->label('اللون'),
                    TextEntry::make('plate_number')->label('اللوحة'),
                ]),
            Section::make('الأداء')
                ->columns(4)
                ->schema([
                    TextEntry::make('completed_count')->label('رحلات مكتملة'),
                    TextEntry::make('earnings')->label('مجموع الأجور')->numeric()->suffix(' ل.س')->placeholder('0'),
                    TextEntry::make('rating_avg')
                        ->label('متوسط التقييم')
                        ->formatStateUsing(fn ($state): string => $state ? '★ '.number_format((float) $state, 1) : '—')
                        ->placeholder('—'),
                    IconEntry::make('live')
                        ->label('متصل الآن')
                        ->state(fn (Driver $r): bool => (bool) $r->isLive())
                        ->boolean(),
                    TextEntry::make('location_updated_at')
                        ->label('آخر موقع')
                        ->since()
                        ->placeholder('—')
                        ->url(fn (Driver $r): ?string => $r->lat === null ? null
                            : "https://www.openstreetmap.org/?mlat={$r->lat}&mlon={$r->lng}#map=17/{$r->lat}/{$r->lng}", true),
                ]),
        ]);
    }

    public static function getRelations(): array
    {
        return [RidesRelationManager::class];
    }

    public static function canCreate(): bool
    {
        // Drivers apply from the app.
        return false;
    }

    public static function getPages(): array
    {
        return [
            'index' => ListDrivers::route('/'),
            'view' => ViewDriver::route('/{record}'),
            'edit' => EditDriver::route('/{record}/edit'),
        ];
    }
}
