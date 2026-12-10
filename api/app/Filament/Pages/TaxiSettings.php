<?php

namespace App\Filament\Pages;

use App\Models\Setting;
use App\Services\Taxi\TripEstimator;
use BackedEnum;
use Filament\Forms\Components\TextInput;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Components\Utilities\Get;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

/** Fares and dispatch rules, changed without touching code. */
class TaxiSettings extends Page
{
    protected static string|BackedEnum|null $navigationIcon = Heroicon::OutlinedAdjustmentsHorizontal;

    protected static string|UnitEnum|null $navigationGroup = 'الإعدادات';

    protected static ?string $navigationLabel = 'التسعير والتكسي';

    protected static ?string $title = 'إعدادات التسعير والتكسي';

    protected static ?string $slug = 'taxi-settings';

    protected string $view = 'filament.pages.taxi-settings';

    /** @var array<string, mixed> */
    public ?array $data = [];

    public function mount(): void
    {
        $fare = Setting::fare();
        $this->form->fill([
            'base' => $fare['base'],
            'per_km' => $fare['per_km'],
            'per_minute' => $fare['per_minute'],
            'minimum' => $fare['minimum'],
            'round_to' => $fare['round_to'],
            'dispatch_radius_km' => Setting::taxi('dispatch_radius_m') / 1000,
            'request_ttl_minutes' => Setting::taxi('request_ttl_minutes'),
        ]);
    }

    public function form(Schema $schema): Schema
    {
        $money = fn (string $name, string $label) => TextInput::make($name)
            ->label($label)
            ->numeric()
            ->integer()
            ->minValue(0)
            ->maxValue(1_000_000)
            ->required()
            ->suffix('ل.س')
            ->live(debounce: 400);

        return $schema
            ->statePath('data')
            ->components([
                Section::make('تعرفة التكسي')
                    ->description('بالليرة السورية الجديدة. الأجرة = فتحة العداد + (الكيلومترات × سعر الكم) + (الدقائق × سعر الدقيقة)، وما بتنزل تحت الحد الأدنى.')
                    ->columns(3)
                    ->schema([
                        $money('base', 'فتحة العداد'),
                        $money('per_km', 'سعر الكيلومتر'),
                        $money('per_minute', 'سعر الدقيقة'),
                        $money('minimum', 'الحد الأدنى للأجرة'),
                        TextInput::make('round_to')
                            ->label('تقريب الأجرة لأقرب')
                            ->helperText('مثلاً 5 أو 10، لتسهيل الفراطة.')
                            ->numeric()
                            ->integer()
                            ->minValue(1)
                            ->maxValue(10_000)
                            ->required()
                            ->suffix('ل.س')
                            ->live(debounce: 400),
                        TextEntry::make('preview')
                            ->label('أمثلة بالأسعار الحالية')
                            ->columnSpanFull()
                            ->state(fn (Get $get): string => $this->preview($get)),
                    ]),
                Section::make('توزيع الطلبات')
                    ->columns(2)
                    ->schema([
                        TextInput::make('dispatch_radius_km')
                            ->label('نصف قطر البحث عن سائقين')
                            ->helperText('السائق بيشوف الطلبات اللي ضمن هالمسافة منه.')
                            ->numeric()
                            ->minValue(0.5)
                            ->maxValue(50)
                            ->step(0.5)
                            ->required()
                            ->suffix('كم'),
                        TextInput::make('request_ttl_minutes')
                            ->label('مدة انتظار الطلب')
                            ->helperText('إذا ما قبل حدا الطلب خلال هالمدة بينلغى ويتبلّغ الراكب.')
                            ->numeric()
                            ->integer()
                            ->minValue(1)
                            ->maxValue(60)
                            ->required()
                            ->suffix('دقيقة'),
                    ]),
            ]);
    }

    private function preview(Get $get): string
    {
        $f = [
            'base' => (int) $get('base'),
            'per_km' => (int) $get('per_km'),
            'per_minute' => (int) $get('per_minute'),
            'minimum' => (int) $get('minimum'),
            'round_to' => max(1, (int) $get('round_to')),
        ];
        $fare = fn (int $km, int $min) => max(
            $f['minimum'],
            ceil(($f['base'] + $f['per_km'] * $km + $f['per_minute'] * $min) / $f['round_to']) * $f['round_to'],
        );

        return sprintf(
            'مشوار قصير (2 كم، 6 د): %s ل.س · مشوار متوسط (5 كم، 15 د): %s ل.س · مشوار طويل (12 كم، 30 د): %s ل.س',
            number_format($fare(2, 6)),
            number_format($fare(5, 15)),
            number_format($fare(12, 30)),
        );
    }

    public function save(): void
    {
        $data = $this->form->getState();

        Setting::put('taxi.fare', [
            'base' => (int) $data['base'],
            'per_km' => (int) $data['per_km'],
            'per_minute' => (int) $data['per_minute'],
            'minimum' => (int) $data['minimum'],
            'round_to' => (int) $data['round_to'],
        ]);
        Setting::put('taxi.dispatch_radius_m', (int) round($data['dispatch_radius_km'] * 1000));
        Setting::put('taxi.request_ttl_minutes', (int) $data['request_ttl_minutes']);

        $check = app(TripEstimator::class)->fare(5000, 900);
        Notification::make()
            ->title('انحفظت الإعدادات')
            ->body('الطلبات الجديدة بتنحسب بالأسعار الجديدة. مشوار 5 كم/15 د = '.number_format($check).' ل.س')
            ->success()
            ->send();
    }
}
