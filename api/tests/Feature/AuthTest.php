<?php

namespace Tests\Feature;

use App\Models\User;
use App\Support\SyrianPhone;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class AuthTest extends TestCase
{
    use RefreshDatabase;

    public function test_register_normalizes_phone_and_returns_token(): void
    {
        $response = $this->postJson('/api/auth/register', [
            'name' => ' قاسم ',
            'phone' => '0912 345 678',
            'password' => 'secret123',
        ]);

        $response->assertCreated()
            ->assertJsonPath('user.name', 'قاسم')
            ->assertJsonPath('user.phone', '+963912345678')
            ->assertJsonStructure(['token'])
            ->assertJsonMissingPath('user.password');

        $this->assertDatabaseHas('users', ['phone' => '+963912345678']);
    }

    public function test_register_rejects_duplicates_in_any_format(): void
    {
        User::factory()->create(['phone' => '+963912345678']);

        $this->postJson('/api/auth/register', [
            'name' => 'Someone',
            'phone' => '00963912345678',
            'password' => 'secret123',
        ])->assertUnprocessable()
            ->assertJsonPath('errors.phone.0', 'يوجد حساب مسجّل بهذا الرقم.');
    }

    public function test_register_validates_in_arabic(): void
    {
        $this->postJson('/api/auth/register', [
            'name' => 'Someone',
            'phone' => '0112345678', // landline, not mobile
            'password' => 'onlyletters',
        ])->assertUnprocessable()
            ->assertJsonPath('errors.phone.0', 'أدخل رقم موبايل سوري صحيح، مثل 0912345678.')
            ->assertJsonPath('errors.password.0', 'كلمة المرور يجب أن تحتوي على أحرف وأرقام معًا.');
    }

    public function test_login_with_any_phone_format(): void
    {
        User::factory()->create(['phone' => '+963933111222', 'password' => 'secret123']);

        $this->postJson('/api/auth/login', [
            'phone' => '+963 933 111 222',
            'password' => 'secret123',
        ])->assertOk()->assertJsonStructure(['token', 'user' => ['id', 'name', 'phone']]);
    }

    public function test_login_failure_does_not_reveal_whether_number_exists(): void
    {
        User::factory()->create(['phone' => '+963933111222', 'password' => 'secret123']);
        $message = 'رقم الهاتف أو كلمة المرور غير صحيحة.';

        $this->postJson('/api/auth/login', ['phone' => '0933111222', 'password' => 'wrong'])
            ->assertUnprocessable()->assertJsonPath('errors.phone.0', $message);
        $this->postJson('/api/auth/login', ['phone' => '0999999999', 'password' => 'wrong'])
            ->assertUnprocessable()->assertJsonPath('errors.phone.0', $message);
    }

    public function test_me_and_logout_with_token(): void
    {
        $token = $this->postJson('/api/auth/register', [
            'name' => 'قاسم',
            'phone' => '0912345678',
            'password' => 'secret123',
        ])->json('token');

        $this->withToken($token)->getJson('/api/auth/me')
            ->assertOk()->assertJsonPath('user.phone', '+963912345678');

        $this->withToken($token)->postJson('/api/auth/logout')->assertNoContent();

        // Token is revoked server-side.
        $this->app['auth']->forgetGuards();
        $this->withToken($token)->getJson('/api/auth/me')->assertUnauthorized();
    }

    public function test_me_requires_auth(): void
    {
        $this->getJson('/api/auth/me')->assertUnauthorized();
    }

    public function test_phone_normalization(): void
    {
        foreach (['0912345678', '912345678', '+963912345678', '00963912345678',
            '963-91-234-5678', '٠٩١٢٣٤٥٦٧٨'] as $input) {
            $this->assertSame('+963912345678', SyrianPhone::normalize($input), $input);
        }
        foreach (['0112345678', '09123', '+962791234567', 'abc', ''] as $input) {
            $this->assertNull(SyrianPhone::normalize($input), $input);
        }
    }
}
