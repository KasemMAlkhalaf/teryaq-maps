<?php

use App\Http\Controllers\AuthController;
use App\Http\Controllers\Taxi\BankWebhookController;
use App\Http\Controllers\Taxi\DriverController;
use App\Http\Controllers\Taxi\RideController;
use App\Http\Controllers\Transit\TrackerController;
use App\Http\Controllers\Transit\TransitController;
use Illuminate\Support\Facades\Route;

Route::prefix('auth')->group(function () {
    // Throttled per IP to slow down password guessing and signup spam.
    Route::middleware('throttle:10,1')->group(function () {
        Route::post('register', [AuthController::class, 'register']);
        Route::post('login', [AuthController::class, 'login']);
    });

    Route::middleware(['auth:sanctum', 'active'])->group(function () {
        Route::get('me', [AuthController::class, 'me']);
        Route::post('logout', [AuthController::class, 'logout']);
    });
});

// Teryaq Taxi. The apps poll these every few seconds for now; a WebSocket
// channel (Laravel Reverb) can replace the polling later.
Route::middleware(['auth:sanctum', 'active', 'throttle:120,1'])->group(function () {
    Route::prefix('taxi')->controller(RideController::class)->group(function () {
        Route::post('quote', 'quote');
        Route::post('rides', 'store');
        Route::get('rides/current', 'current');
        Route::get('rides/{ride}', 'show');
        Route::post('rides/{ride}/cancel', 'cancel');
        Route::post('rides/{ride}/rate', 'rate');
    });

    Route::prefix('driver')->controller(DriverController::class)->group(function () {
        Route::get('/', 'show');
        Route::post('/', 'register');
        Route::post('availability', 'availability');
        Route::post('location', 'location');
        Route::get('rides/available', 'available');
        Route::get('rides/current', 'current');
        Route::post('rides/{ride}/accept', 'accept');
        Route::post('rides/{ride}/arrived', 'arrived');
        Route::post('rides/{ride}/start', 'start');
        Route::post('rides/{ride}/complete', 'complete');
        Route::post('rides/{ride}/release', 'release');
    });
});

// Teryaq Transport. Public: riders don't need an account to see buses.
Route::prefix('transit')->middleware('throttle:120,1')->controller(TransitController::class)->group(function () {
    Route::get('stops/nearby', 'nearby');
    Route::get('stops/{stop}', 'stop');
    Route::get('lines', 'lines');
    Route::get('lines/{line}', 'line');
    Route::get('cities', 'cities');
    Route::get('trips', 'trips');
    Route::get('plan', 'plan');
});

// Vehicle trackers authenticate with the vehicle's code (X-Vehicle-Code).
Route::prefix('transit/tracker')->middleware('throttle:30,1')->controller(TrackerController::class)->group(function () {
    Route::get('/', 'show');
    Route::post('location', 'location');
});

// Signed events from Teryaq Bank (ride payments).
Route::post('payments/teryaq-bank/webhook', BankWebhookController::class)->middleware('throttle:120,1');
