<?php

namespace App\Filament\Resources\TransitStops;

use App\Filament\Resources\TransitStops\Pages\ManageTransitStops;
use App\Models\TransitStop;
use BackedEnum;
use Filament\Actions\DeleteAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\TextInput;
use Filament\Resources\Resource;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use UnitEnum;

class TransitStopResource extends Resource
{
    protected static ?string $model = TransitStop::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedMapPin;

    protected static string|UnitEnum|null $navigationGroup = 'النقل العام';

    protected static ?int $navigationSort = 2;

    protected static ?string $modelLabel = 'موقف';

    protected static ?string $pluralModelLabel = 'المواقف';

    public static function form(Schema $schema): Schema
    {
        return $schema->columns(2)->components([
            TextInput::make('name')->label('الاسم')->required()->maxLength(120),
            TextInput::make('city')->label('المدينة')->required()->maxLength(60)->default('دمشق'),
            TextInput::make('lat')
                ->label('خط العرض')
                ->helperText('من OpenStreetMap: كبسة يمين ← "عرض العنوان".')
                ->numeric()->required()->minValue(32.2)->maxValue(37.4),
            TextInput::make('lng')->label('خط الطول')->numeric()->required()->minValue(35.6)->maxValue(42.5),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('name')
            ->modifyQueryUsing(fn ($query) => $query->withCount('lines'))
            ->columns([
                TextColumn::make('name')->label('الموقف')->searchable(),
                TextColumn::make('city')->label('المدينة')->sortable(),
                TextColumn::make('lines_count')->label('خطوط')->sortable(),
                TextColumn::make('lat')
                    ->label('الموقع')
                    ->formatStateUsing(fn (TransitStop $r): string => "{$r->lat}, {$r->lng}")
                    ->url(fn (TransitStop $r): string => "https://www.openstreetmap.org/?mlat={$r->lat}&mlon={$r->lng}#map=18/{$r->lat}/{$r->lng}", true)
                    ->extraAttributes(['dir' => 'ltr']),
            ])
            ->filters([
                SelectFilter::make('city')
                    ->label('المدينة')
                    ->options(fn () => TransitStop::distinct()->orderBy('city')->pluck('city', 'city')),
            ])
            ->recordActions([EditAction::make(), DeleteAction::make()]);
    }

    public static function getPages(): array
    {
        return ['index' => ManageTransitStops::route('/')];
    }
}
