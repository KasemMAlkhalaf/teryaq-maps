<?php

namespace App\Filament\Resources\Users;

use App\Filament\Resources\Drivers\DriverResource;
use App\Filament\Resources\Drivers\RelationManagers\RidesRelationManager;
use App\Filament\Resources\Users\Pages\CreateUser;
use App\Filament\Resources\Users\Pages\EditUser;
use App\Filament\Resources\Users\Pages\ListUsers;
use App\Filament\Resources\Users\Pages\ViewUser;
use App\Models\Driver;
use App\Models\User;
use App\Support\SyrianPhone;
use BackedEnum;
use Closure;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\EditAction;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Infolists\Components\IconEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\Filter;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

class UserResource extends Resource
{
    protected static ?string $model = User::class;

    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedUsers;

    protected static string|UnitEnum|null $navigationGroup = 'المستخدمون';

    protected static ?string $modelLabel = 'مستخدم';

    protected static ?string $pluralModelLabel = 'المستخدمون';

    protected static ?string $recordTitleAttribute = 'name';

    public static function getGloballySearchableAttributes(): array
    {
        return ['name'];
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with('driver')->withCount('rides');
    }

    public static function suspendAction(): Action
    {
        return Action::make('suspend')
            ->label('إيقاف الحساب')
            ->icon(Heroicon::OutlinedLockClosed)
            ->color('danger')
            ->visible(fn (User $record): bool => ! $record->isSuspended() && $record->id !== auth()->id())
            ->modalHeading('إيقاف الحساب؟')
            ->modalDescription('بيطلع من التطبيق على كل الأجهزة وما بيقدر يرجع يفوت لحتى ترجعو.')
            ->schema([
                Textarea::make('reason')->label('السبب (للفريق بس)')->maxLength(255),
            ])
            ->action(function (User $record, array $data): void {
                $record->suspend($data['reason'] ?? null);
                Notification::make()->title('انوقف الحساب')->success()->send();
            });
    }

    public static function unsuspendAction(): Action
    {
        return Action::make('unsuspend')
            ->label('إعادة التفعيل')
            ->icon(Heroicon::OutlinedLockOpen)
            ->color('success')
            ->visible(fn (User $record): bool => $record->isSuspended())
            ->requiresConfirmation()
            ->action(function (User $record): void {
                $record->unsuspend();
                Notification::make()->title('رجع الحساب فعّال')->success()->send();
            });
    }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make()
                ->columns(2)
                ->schema([
                    TextInput::make('name')->label('الاسم')->required()->minLength(2)->maxLength(100),
                    TextInput::make('phone')
                        ->label('رقم الموبايل')
                        ->required()
                        ->tel()
                        ->extraInputAttributes(['dir' => 'ltr'])
                        ->rule(fn (?User $record): Closure => function (string $attribute, $value, Closure $fail) use ($record): void {
                            $phone = SyrianPhone::normalize($value);
                            if (! $phone) {
                                $fail('أدخل رقم موبايل سوري صحيح، مثل 0912345678.');
                            } elseif (User::where('phone', $phone)->whereKeyNot($record?->id)->exists()) {
                                $fail('يوجد حساب مسجّل بهذا الرقم.');
                            }
                        })
                        ->dehydrateStateUsing(fn (string $state): string => SyrianPhone::normalize($state) ?? $state),
                    TextInput::make('password')
                        ->label('كلمة المرور')
                        ->password()
                        ->revealable()
                        ->minLength(8)
                        ->required(fn (string $operation): bool => $operation === 'create')
                        ->dehydrated(fn (?string $state): bool => filled($state))
                        ->helperText(fn (string $operation): ?string => $operation === 'edit' ? 'اتركها فاضية لتضل متل ما هي.' : null),
                    Toggle::make('is_admin')
                        ->label('صلاحية الإدارة')
                        ->helperText('بيقدر يفوت على لوحة الإدارة.')
                        // Don't let an admin lock themselves out.
                        ->disabled(fn (?User $record): bool => $record?->id === auth()->id()),
                ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('name')->label('الاسم')->searchable()->sortable(),
                TextColumn::make('phone')
                    ->label('الموبايل')
                    ->formatStateUsing(fn (string $state): string => SyrianPhone::display($state))
                    ->searchable(query: fn (Builder $query, string $search) => ($d = SyrianPhone::searchDigits($search))
                        ? $query->where('phone', 'like', "%{$d}%")
                        : $query->whereRaw('1 = 0')),
                TextColumn::make('roles')
                    ->label('الدور')
                    ->badge()
                    ->state(fn (User $r): array => array_values(array_filter([
                        $r->is_admin ? 'مدير' : null,
                        $r->driver ? 'سائق' : null,
                    ])) ?: ['راكب'])
                    ->color(fn (string $state): string => match ($state) {
                        'مدير' => 'danger',
                        'سائق' => 'warning',
                        default => 'gray',
                    }),
                TextColumn::make('suspended_at')
                    ->label('الحالة')
                    ->badge()
                    ->state(fn (User $r): string => $r->isSuspended() ? 'موقوف' : 'فعّال')
                    ->color(fn (string $state): string => $state === 'موقوف' ? 'danger' : 'success')
                    ->tooltip(fn (User $r): ?string => $r->suspension_reason),
                TextColumn::make('rides_count')->label('رحلاته كراكب')->sortable(),
                TextColumn::make('created_at')->label('التسجيل')->since()->sortable(),
            ])
            ->filters([
                TernaryFilter::make('suspended')
                    ->label('الحالة')
                    ->placeholder('الكل')
                    ->trueLabel('الموقوفون')
                    ->falseLabel('الفعّالون')
                    ->queries(
                        true: fn (Builder $query) => $query->whereNotNull('suspended_at'),
                        false: fn (Builder $query) => $query->whereNull('suspended_at'),
                    ),
                Filter::make('admins')->label('المدراء')->query(fn (Builder $query) => $query->where('is_admin', true))->toggle(),
                Filter::make('drivers')->label('السائقون')->query(fn (Builder $query) => $query->has('driver'))->toggle(),
            ])
            ->recordActions([
                ActionGroup::make([
                    ViewAction::make(),
                    EditAction::make(),
                    static::suspendAction(),
                    static::unsuspendAction(),
                ]),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make()
                ->columns(3)
                ->schema([
                    TextEntry::make('name')->label('الاسم'),
                    TextEntry::make('phone')->label('الموبايل')->formatStateUsing(fn (?string $state): string => SyrianPhone::display($state)),
                    TextEntry::make('created_at')->label('التسجيل')->dateTime('Y-m-d H:i'),
                    IconEntry::make('is_admin')->label('صلاحية الإدارة')->boolean(),
                    TextEntry::make('driver.status')
                        ->label('سائق')
                        ->placeholder('لا')
                        ->formatStateUsing(fn (?string $state): string => Driver::STATUS_LABELS[$state] ?? 'لا')
                        ->url(fn (User $r): ?string => $r->driver ? DriverResource::getUrl('view', ['record' => $r->driver]) : null),
                    TextEntry::make('rides_count')->label('رحلاته كراكب'),
                    TextEntry::make('suspended_at')
                        ->label('موقوف منذ')
                        ->dateTime('Y-m-d H:i')
                        ->color('danger')
                        ->visible(fn (User $r): bool => $r->isSuspended()),
                    TextEntry::make('suspension_reason')
                        ->label('سبب الإيقاف')
                        ->placeholder('—')
                        ->visible(fn (User $r): bool => $r->isSuspended()),
                ]),
        ]);
    }

    public static function getRelations(): array
    {
        return [RidesRelationManager::class];
    }

    public static function getPages(): array
    {
        return [
            'index' => ListUsers::route('/'),
            'create' => CreateUser::route('/create'),
            'view' => ViewUser::route('/{record}'),
            'edit' => EditUser::route('/{record}/edit'),
        ];
    }
}
