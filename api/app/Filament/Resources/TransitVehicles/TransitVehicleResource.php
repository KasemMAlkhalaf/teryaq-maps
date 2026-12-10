<?php

namespace App\Filament\Resources\TransitVehicles;

use App\Filament\Resources\TransitVehicles\Pages\ManageTransitVehicles;
use App\Models\TransitLine;
use App\Models\TransitVehicle;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\DeleteAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use UnitEnum;

class TransitVehicleResource extends Resource
{
    protected static ?string $model = TransitVehicle::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedTruck;

    protected static string|UnitEnum|null $navigationGroup = 'النقل العام';

    protected static ?int $navigationSort = 3;

    protected static ?string $modelLabel = 'مركبة';

    protected static ?string $pluralModelLabel = 'المركبات';

    public static function form(Schema $schema): Schema
    {
        return $schema->columns(2)->components([
            TextInput::make('plate_number')->label('رقم اللوحة')->required()->maxLength(30)->unique(ignoreRecord: true),
            Select::make('type')->label('النوع')->options(TransitLine::TYPE_LABELS)->required(),
            Select::make('line_id')
                ->label('الخط')
                ->relationship('line', 'name')
                ->searchable()
                ->preload(),
            TextInput::make('capacity')->label('عدد الركاب')->numeric()->integer()->minValue(1)->default(14),
            Toggle::make('is_active')->label('فعّالة')->default(true),
        ]);
    }

    public static function trackerCodeAction(): Action
    {
        return Action::make('trackerCode')
            ->label('رمز التتبع')
            ->icon(Heroicon::OutlinedKey)
            ->requiresConfirmation()
            ->modalHeading('إنشاء رمز تتبع جديد؟')
            ->modalDescription('السائق بيكتب الرمز بتطبيق ترياق (حسابي ← تتبع مركبة) ليصير موبايله يبعت موقع المركبة. إذا كان في رمز قديم، بيوقف.')
            ->action(function (TransitVehicle $record): void {
                $code = $record->issueTrackerCode();
                Notification::make()
                    ->title("رمز التتبع لـ {$record->plate_number}: $code")
                    ->body('انسخه وأعطيه للسائق. ما رح ينعرض مرة تانية.')
                    ->success()
                    ->persistent()
                    ->send();
            });
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('plate_number')
            ->poll('30s')
            ->columns([
                TextColumn::make('plate_number')->label('اللوحة')->searchable(),
                TextColumn::make('line.name')->label('الخط')->placeholder('بدون خط')->searchable(),
                TextColumn::make('type')
                    ->label('النوع')
                    ->badge()
                    ->formatStateUsing(fn (string $state): string => TransitLine::TYPE_LABELS[$state] ?? $state),
                IconColumn::make('live')
                    ->label('متصلة')
                    ->state(fn (TransitVehicle $r): bool => (bool) $r->isLive())
                    ->boolean(),
                TextColumn::make('location_updated_at')->label('آخر موقع')->since()->placeholder('ما بعتت لسا'),
                IconColumn::make('tracker_token_hash')
                    ->label('عندها رمز')
                    ->state(fn (TransitVehicle $r): bool => $r->tracker_token_hash !== null)
                    ->boolean(),
            ])
            ->filters([
                SelectFilter::make('line_id')->label('الخط')->relationship('line', 'name'),
                SelectFilter::make('type')->label('النوع')->options(TransitLine::TYPE_LABELS),
            ])
            ->recordActions([
                static::trackerCodeAction(),
                ActionGroup::make([EditAction::make(), DeleteAction::make()]),
            ]);
    }

    public static function getPages(): array
    {
        return ['index' => ManageTransitVehicles::route('/')];
    }
}
