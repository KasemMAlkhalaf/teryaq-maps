<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * How a ride is paid. Cash stays the default; `teryaq_pay` means the rider
 * pays from their Teryaq Bank wallet when the ride ends (a payment request
 * at the bank, confirmed by the bank's signed webhook).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('rides', function (Blueprint $table) {
            $table->string('payment_method', 20)->default('cash'); // cash | teryaq_pay
            $table->string('payment_status', 20)->nullable(); // pending | paid | failed (teryaq_pay only)
            $table->string('payment_reference', 40)->nullable()->index(); // the bank's pi_…
        });
    }

    public function down(): void
    {
        Schema::table('rides', function (Blueprint $table) {
            $table->dropColumn(['payment_method', 'payment_status', 'payment_reference']);
        });
    }
};
