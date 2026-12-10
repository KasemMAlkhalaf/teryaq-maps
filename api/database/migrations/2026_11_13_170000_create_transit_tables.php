<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('transit_stops', function (Blueprint $table) {
            $table->id();
            $table->string('name', 120);
            $table->string('city', 60)->index();
            $table->decimal('lat', 10, 7);
            $table->decimal('lng', 10, 7);
            $table->timestamps();
            $table->index(['lat', 'lng']);
        });

        // One line = one direction. The way back is its own line.
        Schema::create('transit_lines', function (Blueprint $table) {
            $table->id();
            $table->string('name', 150);
            $table->string('code', 20)->nullable();
            // microbus (سرفيس) | city_bus | intercity
            $table->string('type', 20)->index();
            $table->string('operator', 100)->nullable();
            $table->string('color', 9)->default('#0B7A6E');
            $table->unsignedInteger('fare');
            $table->boolean('is_active')->default(true);
            $table->timestamps();
        });

        Schema::create('transit_line_stops', function (Blueprint $table) {
            $table->id();
            $table->foreignId('line_id')->constrained('transit_lines')->cascadeOnDelete();
            $table->foreignId('stop_id')->constrained('transit_stops')->cascadeOnDelete();
            $table->unsignedSmallInteger('position');
            // Typical travel time from the first stop; drives arrival estimates.
            $table->unsignedSmallInteger('minutes_from_start');
            $table->timestamps();
            $table->index(['line_id', 'position']);
        });

        Schema::create('transit_vehicles', function (Blueprint $table) {
            $table->id();
            $table->foreignId('line_id')->nullable()->constrained('transit_lines')->nullOnDelete();
            $table->string('plate_number', 30)->unique();
            $table->string('type', 20);
            $table->unsignedSmallInteger('capacity')->default(14);
            // SHA-256 of the code typed into the tracker phone.
            $table->string('tracker_token_hash', 64)->nullable()->unique();
            $table->decimal('lat', 10, 7)->nullable();
            $table->decimal('lng', 10, 7)->nullable();
            $table->float('speed_kmh')->nullable();
            $table->timestamp('location_updated_at')->nullable();
            $table->boolean('is_active')->default(true);
            $table->timestamps();
        });

        // Timetable for intercity lines (city buses and microbuses run continuously).
        Schema::create('transit_departures', function (Blueprint $table) {
            $table->id();
            $table->foreignId('line_id')->constrained('transit_lines')->cascadeOnDelete();
            $table->time('departs_at');
            // Days of week it runs (0 = Sunday ... 6 = Saturday); null = every day.
            $table->json('days')->nullable();
            $table->unsignedInteger('price')->nullable();
            $table->unsignedSmallInteger('seats')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('transit_departures');
        Schema::dropIfExists('transit_vehicles');
        Schema::dropIfExists('transit_line_stops');
        Schema::dropIfExists('transit_lines');
        Schema::dropIfExists('transit_stops');
    }
};
