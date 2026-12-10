<?php

namespace App\Filament\Resources\TransitLines\RelationManagers;

use App\Models\TransitDeparture;
use App\Models\TransitLine;
use Filament\Actions\CreateAction;
use Filament\Actions\DeleteAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\CheckboxList;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\TimePicker;
use Filament\Resources\RelationManagers\RelationManager;
use Filament\Schemas\Schema;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Model;

/** Timetable of an intercity line. */
class DeparturesRelationManager extends RelationManager
{
    protected static string $relationship = 'departures';

    protected static ?string $title = 'مواعيد الانطلاق';

    protected static ?string $modelLabel = 'موعد';

    public static function canViewForRecord(Model $ownerRecord, string $pageClass): bool
    {
        return $ownerRecord->type === TransitLine::INTERCITY;
    }

    public function form(Schema $schema): Schema
    {
        return $schema->components([
            TimePicker::make('departs_at')->label('ساعة الانطلاق من أول موقف')->seconds(false)->required(),
            TextInput::make('price')
                ->label('السعر')
                ->helperText('اتركه فاضي لتنطبق أجرة الخط.')
                ->numeric()->integer()->minValue(0)->suffix('ل.س'),
            TextInput::make('seats')->label('عدد المقاعد')->numeric()->integer()->minValue(1),
            CheckboxList::make('days')
                ->label('الأيام')
                ->helperText('اتركها كلها فاضية إذا الرحلة كل يوم.')
                ->options(TransitDeparture::DAY_LABELS)
                ->columns(4)
                ->columnSpanFull(),
        ]);
    }

    public function table(Table $table): Table
    {
        return $table
            ->defaultSort('departs_at')
            ->columns([
                TextColumn::make('departs_at')->label('الانطلاق')->time('H:i'),
                TextColumn::make('price')
                    ->label('السعر')
                    ->formatStateUsing(fn ($state): string => number_format((int) $state).' ل.س')
                    ->placeholder('أجرة الخط'),
                TextColumn::make('seats')->label('مقاعد')->placeholder('—'),
                TextColumn::make('days')
                    ->label('الأيام')
                    ->state(fn (TransitDeparture $r): string => empty($r->days)
                        ? 'كل يوم'
                        : collect($r->days)->map(fn ($d) => TransitDeparture::DAY_LABELS[(int) $d])->join('، ')),
            ])
            ->headerActions([CreateAction::make()->label('موعد جديد')])
            ->recordActions([EditAction::make(), DeleteAction::make()]);
    }
}
