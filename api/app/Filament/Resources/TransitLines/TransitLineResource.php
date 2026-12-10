<?php

namespace App\Filament\Resources\TransitLines;

use App\Filament\Resources\TransitLines\Pages\CreateTransitLine;
use App\Filament\Resources\TransitLines\Pages\EditTransitLine;
use App\Filament\Resources\TransitLines\Pages\ListTransitLines;
use App\Filament\Resources\TransitLines\RelationManagers\DeparturesRelationManager;
use App\Models\TransitLine;
use App\Models\TransitStop;
use BackedEnum;
use Filament\Actions\EditAction;
use Filament\Forms\Components\ColorPicker;
use Filament\Forms\Components\Repeater;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\ColorColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Columns\ToggleColumn;
use Filament\Tables\Filters\Filter;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

class TransitLineResource extends Resource
{
    protected static ?string $model = TransitLine::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedArrowsRightLeft;

    protected static string|UnitEnum|null $navigationGroup = 'النقل العام';

    protected static ?int $navigationSort = 1;

    protected static ?string $modelLabel = 'خط';

    protected static ?string $pluralModelLabel = 'الخطوط';

    protected static ?string $recordTitleAttribute = 'name';

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()
            ->withCount(['lineStops', 'vehicles as live_count' => fn ($query) => $query->live()]);
    }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الخط')
                ->columns(3)
                ->schema([
                    TextInput::make('name')
                        ->label('الاسم')
                        ->placeholder('مزة جبل – كراجات')
                        ->helperText('كل اتجاه خط لحالو: الرجعة خط تاني.')
                        ->required()
                        ->maxLength(150)
                        ->columnSpan(2),
                    TextInput::make('code')->label('رقم الخط')->maxLength(20),
                    Select::make('type')
                        ->label('النوع')
                        ->options(TransitLine::TYPE_LABELS)
                        ->required(),
                    TextInput::make('operator')->label('الشركة / المشغّل')->maxLength(100),
                    TextInput::make('fare')
                        ->label('الأجرة')
                        ->helperText('لخطوط المحافظات: السعر الافتراضي إذا الرحلة ما إلها سعر.')
                        ->numeric()->integer()->minValue(0)->required()->suffix('ل.س'),
                    ColorPicker::make('color')->label('لون الخط على الخريطة')->default('#0B7A6E'),
                    Toggle::make('is_active')->label('فعّال')->default(true),
                ]),
            Section::make('المواقف بالترتيب')
                ->description('رتّب المواقف متل ما بيمشي الخط، واكتب كم دقيقة بياخد عادةً من أول موقف. منها منحسب وقت الوصول.')
                ->schema([
                    Repeater::make('lineStops')
                        ->hiddenLabel()
                        ->relationship()
                        ->orderColumn('position')
                        ->reorderable()
                        ->columns(2)
                        ->minItems(2)
                        ->addActionLabel('إضافة موقف')
                        ->schema([
                            Select::make('stop_id')
                                ->label('الموقف')
                                ->options(fn () => TransitStop::orderBy('city')->orderBy('name')->get()
                                    ->mapWithKeys(fn (TransitStop $s) => [$s->id => "{$s->name} ({$s->city})"]))
                                ->searchable()
                                ->required(),
                            TextInput::make('minutes_from_start')
                                ->label('الدقائق من أول موقف')
                                ->numeric()->integer()->minValue(0)->required()->suffix('د'),
                        ]),
                ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('name')
            ->columns([
                ColorColumn::make('color')->label(''),
                TextColumn::make('name')
                    ->label('الخط')
                    ->description(fn (TransitLine $r): ?string => $r->operator)
                    ->searchable(),
                TextColumn::make('code')->label('الرقم')->placeholder('—'),
                TextColumn::make('type')
                    ->label('النوع')
                    ->badge()
                    ->formatStateUsing(fn (string $state): string => TransitLine::TYPE_LABELS[$state] ?? $state)
                    ->color(fn (string $state): string => match ($state) {
                        TransitLine::MICROBUS => 'warning',
                        TransitLine::CITY_BUS => 'success',
                        default => 'info',
                    }),
                TextColumn::make('source')
                    ->label('المصدر')
                    ->badge()
                    ->state(fn (TransitLine $r): string => match (true) {
                        $r->source === null => 'يدوي',
                        str_starts_with($r->source, 'osm') => 'OpenStreetMap',
                        default => 'تقريبي',
                    })
                    ->color(fn (string $state): string => $state === 'تقريبي' ? 'warning' : 'success')
                    ->tooltip(fn (TransitLine $r): ?string => $r->source === 'تقريبي'
                        ? 'مسار مقترح من معرفة عامة بالخطوط، لازم يتأكد على الأرض.'
                        : $r->source),
                TextColumn::make('line_stops_count')->label('مواقف'),
                TextColumn::make('live_count')->label('مركبات متصلة'),
                TextColumn::make('fare')->label('الأجرة')->numeric()->suffix(' ل.س'),
                ToggleColumn::make('is_active')->label('فعّال'),
            ])
            ->filters([
                SelectFilter::make('type')->label('النوع')->options(TransitLine::TYPE_LABELS),
                Filter::make('approximate')
                    ->label('بحاجة تحقق (تقريبي)')
                    ->query(fn (Builder $query) => $query->where('source', 'تقريبي'))
                    ->toggle(),
            ])
            ->recordActions([EditAction::make()]);
    }

    public static function getRelations(): array
    {
        return [DeparturesRelationManager::class];
    }

    public static function getPages(): array
    {
        return [
            'index' => ListTransitLines::route('/'),
            'create' => CreateTransitLine::route('/create'),
            'edit' => EditTransitLine::route('/{record}/edit'),
        ];
    }
}
