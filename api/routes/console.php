<?php

use App\Models\Driver;
use App\Models\Ride;
use App\Models\User;
use App\Support\SyrianPhone;
use App\Support\TransitDemo;
use App\Support\TransitImport;
use Illuminate\Support\Facades\Artisan;
use Laravel\Sanctum\PersonalAccessToken;

// Load a city's public-transport network from database/data/<city>_transit.json.
//   docker compose exec app php artisan teryaq:transit-import damascus --vehicles=1
//   docker compose exec app php artisan teryaq:transit-import --clear
Artisan::command('teryaq:transit-import {city=damascus} {--vehicles=0 : demo vehicles per line, for the simulator} {--clear}', function (string $city) {
    if ($this->option('clear')) {
        TransitImport::clear();
        $this->info('Imported city lines removed.');

        return 0;
    }
    $r = TransitImport::fromFile(
        database_path("data/{$city}_transit.json"),
        (int) $this->option('vehicles'),
    );
    $this->info("Imported {$r['lines']} lines ({$r['approximate']} approximate), {$r['stops']} stops, {$r['vehicles']} demo vehicles.");

    return 0;
})->purpose('Import a city public-transport network');

// Demo public-transport network (approximate, labelled تجريبي), or remove it.
//   docker compose exec app php artisan teryaq:transit-demo [--clear]
Artisan::command('teryaq:transit-demo {--clear}', function () {
    if ($this->option('clear')) {
        TransitDemo::clear();
        $this->info('Demo transit data removed.');

        return 0;
    }
    $this->info('Seeded '.TransitDemo::seed().'.');
    $this->line('Run teryaq:transit-simulate to keep the demo vehicles moving.');

    return 0;
})->purpose('Load (or --clear) a demo transit network');

// Moves demo vehicles along their lines like live GPS. Ctrl+C to stop.
//   docker compose exec app php artisan teryaq:transit-simulate --speed=3
Artisan::command('teryaq:transit-simulate {--speed=3 : route minutes per real minute} {--once}', function () {
    $step = 5; // seconds between updates
    do {
        $moved = TransitDemo::tick((float) $this->option('speed') * $step / 60);
        if ($this->option('once')) {
            $this->info("Moved $moved vehicles.");

            return 0;
        }
        sleep($step);
    } while (true);
})->purpose('Simulate GPS for the demo transit vehicles');

// Fill the dev database with demo drivers/rides for the admin panel, or remove them.
//   docker compose exec app php artisan teryaq:demo          (admin: 0999900000 / admin1234)
//   docker compose exec app php artisan teryaq:demo --clear
Artisan::command('teryaq:demo {--clear}', function () {
    if (app()->isProduction()) {
        $this->error('Not in production.');

        return 1;
    }
    $demo = User::where('phone', 'like', '+9639999%');
    Ride::whereIn('rider_id', (clone $demo)->select('id'))->delete();
    PersonalAccessToken::where('tokenable_type', User::class)
        ->whereIn('tokenable_id', (clone $demo)->select('id'))->delete();
    $removed = $demo->delete();
    if ($this->option('clear')) {
        $this->info("Removed $removed demo accounts and their rides.");

        return 0;
    }
    require database_path('demo/seed.php');

    return 0;
})->purpose('Load (or --clear) demo data for the admin panel');

// Approve a driver from the terminal (the admin panel does this too).
//   docker compose exec app php artisan taxi:approve-driver 0912345678
Artisan::command('taxi:approve-driver {phone} {--suspend}', function (string $phone) {
    $user = User::where('phone', SyrianPhone::normalize($phone) ?? $phone)->first();
    $driver = $user?->driver;
    if (! $driver) {
        $this->error('No driver application for this phone number.');

        return 1;
    }

    $suspend = $this->option('suspend');
    $driver->forceFill([
        'status' => $suspend ? Driver::SUSPENDED : Driver::APPROVED,
        'approved_at' => $suspend ? null : now(),
        'is_online' => $suspend ? false : $driver->is_online,
    ])->save();

    $this->info(($suspend ? 'Suspended ' : 'Approved ')."{$user->name} ({$driver->vehicle_make} {$driver->plate_number}).");

    return 0;
})->purpose('Approve (or --suspend) a Teryaq Taxi driver by phone number');

// Give an existing account access to the admin panel (/admin).
//   docker compose exec app php artisan teryaq:make-admin 0912345678
Artisan::command('teryaq:make-admin {phone} {--revoke}', function (string $phone) {
    $user = User::where('phone', SyrianPhone::normalize($phone) ?? $phone)->first();
    if (! $user) {
        $this->error('No account with this phone number. Sign up in the app first.');

        return 1;
    }
    $user->forceFill(['is_admin' => ! $this->option('revoke')])->save();
    $this->info(($user->is_admin ? 'Admin access granted to ' : 'Admin access removed from ')."{$user->name}.");

    return 0;
})->purpose('Grant (or --revoke) admin panel access by phone number');
