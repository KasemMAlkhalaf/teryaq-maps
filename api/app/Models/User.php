<?php

namespace App\Models;

// use Illuminate\Contracts\Auth\MustVerifyEmail;
use Database\Factories\UserFactory;
use Filament\Models\Contracts\FilamentUser;
use Filament\Panel;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Attributes\Hidden;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
use Laravel\Sanctum\HasApiTokens;

#[Fillable(['name', 'phone', 'password'])]
#[Hidden(['password', 'remember_token'])]
class User extends Authenticatable implements FilamentUser
{
    /** @use HasFactory<UserFactory> */
    use HasApiTokens, HasFactory, Notifiable;

    /**
     * Get the attributes that should be cast.
     *
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'phone_verified_at' => 'datetime',
            'password' => 'hashed',
            'is_admin' => 'boolean',
            'suspended_at' => 'datetime',
        ];
    }

    public function isSuspended(): bool
    {
        return $this->suspended_at !== null;
    }

    /** Only active admins get into /admin. */
    public function canAccessPanel(Panel $panel): bool
    {
        return $this->is_admin && ! $this->isSuspended();
    }

    /** Blocks the account and signs it out of every device. */
    public function suspend(?string $reason = null): void
    {
        $this->forceFill(['suspended_at' => now(), 'suspension_reason' => $reason])->save();
        $this->tokens()->delete();
        $this->driver?->forceFill(['is_online' => false])->save();
    }

    public function unsuspend(): void
    {
        $this->forceFill(['suspended_at' => null, 'suspension_reason' => null])->save();
    }

    /** The driver profile, if this user applied to drive. */
    public function driver(): HasOne
    {
        return $this->hasOne(Driver::class);
    }

    /** Taxi rides this user ordered as a rider. */
    public function rides(): HasMany
    {
        return $this->hasMany(Ride::class, 'rider_id');
    }
}
