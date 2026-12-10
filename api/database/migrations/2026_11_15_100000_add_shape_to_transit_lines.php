<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('transit_lines', function (Blueprint $table) {
            // The street path, [[lat, lng], ...]; without it the line is drawn stop to stop.
            $table->json('shape')->nullable();
            // Where the data came from: "osm:<relation id>", "تقريبي" (needs checking), or null (entered by hand).
            $table->string('source', 100)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('transit_lines', function (Blueprint $table) {
            $table->dropColumn(['shape', 'source']);
        });
    }
};
