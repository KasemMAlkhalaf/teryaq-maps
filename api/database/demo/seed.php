<?php

// Demo data so the admin panel has something to show: php artisan teryaq:demo
// Every account uses a +9639999xxxxx phone; teryaq:demo --clear removes them all.

use App\Models\Driver;
use App\Models\Ride;
use App\Models\User;

$admin = User::create(['name' => 'مدير تجربة', 'phone' => '+963999900000', 'password' => 'admin1234']);
$admin->forceFill(['is_admin' => true])->save();

$names = ['أبو سامر', 'محمد الحلبي', 'خالد', 'رامي', 'يوسف', 'سلمى', 'لينا', 'أحمد', 'نور', 'هبة'];
$users = collect($names)->map(fn ($n, $i) => User::create([
    'name' => $n, 'phone' => sprintf('+9639999%05d', $i + 1), 'password' => 'secret123',
]));

$cars = [['كيا', 'ريو', 'أصفر'], ['هيونداي', 'أفانتي', 'أبيض'], ['شيري', 'QQ', 'أصفر'], ['سابا', '141', 'أبيض'], ['كيا', 'سيراتو', 'أسود']];
$spots = [[33.5150, 36.3000], [33.5100, 36.2850], [33.5230, 36.2950], [33.5000, 36.3100], [33.5300, 36.3200]];
$drivers = [];
foreach (array_slice($users->all(), 0, 5) as $i => $u) {
    $d = $u->driver()->create([
        'vehicle_make' => $cars[$i][0], 'vehicle_model' => $cars[$i][1], 'vehicle_color' => $cars[$i][2],
        'plate_number' => 'دمشق '.(400100 + $i * 37),
        'company' => $i === 1 ? 'تكسي الشام' : null,
    ]);
    $d->forceFill([
        'status' => $i < 4 ? Driver::APPROVED : Driver::PENDING,
        'approved_at' => $i < 4 ? now()->subDays(10) : null,
        'is_online' => $i < 3,
        'lat' => $spots[$i][0], 'lng' => $spots[$i][1],
        'location_updated_at' => now(),
    ])->save();
    $drivers[] = $d;
}

$places = [
    ['الجامع الأموي', 33.5114, 36.3066], ['قلعة دمشق', 33.5117, 36.3018], ['ساحة الأمويين', 33.5132, 36.2771],
    ['باب توما', 33.5133, 36.3155], ['جامعة دمشق', 33.5110, 36.2900], ['المزة', 33.5000, 36.2450],
    ['ساحة المرجة', 33.5115, 36.2985], ['مشفى المواساة', 33.5050, 36.2700],
];
$riders = array_slice($users->all(), 5);
$comments = ['سائق محترم', 'سيارة نضيفة', null, 'تأخر شوي', null, 'ممتاز'];
for ($day = 13; $day >= 0; $day--) {
    $n = 2 + ($day * 7) % 5;
    for ($k = 0; $k < $n; $k++) {
        [$a, $b] = [$places[($day + $k) % 8], $places[($day + $k + 3) % 8]];
        $cancelled = ($day + $k) % 6 === 0;
        $at = now()->subDays($day)->setTime(8 + ($k * 3) % 13, ($k * 17) % 60);
        $rating = $cancelled ? null : [5, 4, 5, 3, 5, 2, 4][($day + $k) % 7];
        $r = Ride::create([
            'rider_id' => $riders[($day + $k) % 5]->id,
            'driver_id' => $cancelled ? null : $drivers[($day + $k) % 4]->id,
            'status' => $cancelled ? Ride::CANCELLED : Ride::COMPLETED,
            'pickup_lat' => $a[1], 'pickup_lng' => $a[2], 'pickup_label' => $a[0],
            'dropoff_lat' => $b[1], 'dropoff_lng' => $b[2], 'dropoff_label' => $b[0],
            'distance_m' => 1500 + ($k * 900) % 6000, 'duration_s' => 300 + ($k * 200) % 1200,
            'fare' => 100 + ($k * 35) % 200,
            'accepted_at' => $cancelled ? null : $at->copy()->addMinutes(2),
            'completed_at' => $cancelled ? null : $at->copy()->addMinutes(20),
            'cancelled_at' => $cancelled ? $at->copy()->addMinutes(10) : null,
            'cancelled_by' => $cancelled ? 'timeout' : null,
            'rating' => $rating,
            'rating_comment' => $rating ? $comments[($day + $k) % 6] : null,
        ]);
        $r->forceFill(['created_at' => $at, 'updated_at' => $at])->save();
    }
}

// Live: one ride on the way, one request waiting.
Ride::create([
    'rider_id' => $riders[0]->id, 'driver_id' => $drivers[0]->id, 'status' => Ride::ACCEPTED,
    'pickup_lat' => 33.5133, 'pickup_lng' => 36.3155, 'pickup_label' => 'باب توما',
    'dropoff_lat' => 33.5132, 'dropoff_lng' => 36.2771, 'dropoff_label' => 'ساحة الأمويين',
    'distance_m' => 4100, 'duration_s' => 600, 'fare' => 155, 'accepted_at' => now(),
]);
Ride::create([
    'rider_id' => $riders[1]->id, 'status' => Ride::REQUESTED,
    'pickup_lat' => 33.5050, 'pickup_lng' => 36.2700, 'pickup_label' => 'مشفى المواساة',
    'dropoff_lat' => 33.5000, 'dropoff_lng' => 36.2450, 'dropoff_label' => 'المزة',
    'distance_m' => 2600, 'duration_s' => 420, 'fare' => 120,
]);
$users[9]->suspend('رسائل مسيئة للسائقين');

echo 'seeded: '.User::count().' users, '.Driver::count().' drivers, '.Ride::count()." rides\n";
