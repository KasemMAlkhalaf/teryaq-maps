<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            // Can open the admin panel (/admin).
            $table->boolean('is_admin')->default(false);
            // Suspended accounts can't log in or use the app.
            $table->timestamp('suspended_at')->nullable();
            $table->string('suspension_reason', 255)->nullable();
        });

        // Values the team changes from the panel without a deploy (fares, ...).
        Schema::create('settings', function (Blueprint $table) {
            $table->string('key')->primary();
            $table->json('value');
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('settings');
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn(['is_admin', 'suspended_at', 'suspension_reason']);
        });
    }
};
