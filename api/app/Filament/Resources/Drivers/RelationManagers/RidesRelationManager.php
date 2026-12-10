<?php

namespace App\Filament\Resources\Drivers\RelationManagers;

use App\Filament\Resources\Rides\RideResource;
use App\Models\Ride;
use Filament\Actions\ViewAction;
use Filament\Resources\RelationManagers\RelationManager;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;

/** A driver's (or rider's) rides, on their page. */
class RidesRelationManager extends RelationManager
{
    protected static string $relationship = 'rides';

    protected static ?string $title = 'الرحلات';

    public function isReadOnly(): bool
    {
        return true;
    }

    public function table(Table $table): Table
    {
        return $table
            ->defaultSort('id', 'desc')
            ->columns([
                TextColumn::make('id')->label('#'),
                RideResource::statusColumn(),
                TextColumn::make('pickup_label')
                    ->label('من ← إلى')
                    ->formatStateUsing(fn (Ride $r): string => "{$r->pickup_label} ← {$r->dropoff_label}")
                    ->limit(40),
                TextColumn::make('fare')->label('الأجرة')->numeric()->suffix(' ل.س'),
                TextColumn::make('rating')
                    ->label('التقييم')
                    ->formatStateUsing(fn (?int $state): string => $state ? str_repeat('★', $state) : '')
                    ->color('warning')
                    ->placeholder('—'),
                TextColumn::make('rating_comment')->label('التعليق')->placeholder('—')->limit(40),
                TextColumn::make('created_at')->label('الوقت')->since(),
            ])
            ->recordActions([
                ViewAction::make()->url(fn (Ride $r): string => RideResource::getUrl('view', ['record' => $r])),
            ]);
    }
}
