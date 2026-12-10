<?php

namespace App\Http\Controllers;

use App\Http\Requests\LoginRequest;
use App\Http\Requests\RegisterRequest;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\ValidationException;

/**
 * Token-based auth for the mobile/web app (Laravel Sanctum personal access
 * tokens). The app sends `Authorization: Bearer <token>`.
 */
class AuthController extends Controller
{
    public function register(RegisterRequest $request): JsonResponse
    {
        $user = User::create($request->validated());

        return $this->withToken($user, $request, 201);
    }

    public function login(LoginRequest $request): JsonResponse
    {
        $user = User::where('phone', $request->input('phone'))->first();

        if (! $user || ! Hash::check($request->input('password'), $user->password)) {
            // Same message either way, so the API doesn't reveal which
            // numbers have accounts.
            throw ValidationException::withMessages([
                'phone' => 'رقم الهاتف أو كلمة المرور غير صحيحة.',
            ]);
        }

        if ($user->isSuspended()) {
            throw ValidationException::withMessages([
                'phone' => 'حسابك موقوف. تواصل مع ترياق.',
            ]);
        }

        return $this->withToken($user, $request);
    }

    public function me(Request $request): JsonResponse
    {
        return response()->json(['user' => $this->present($request->user())]);
    }

    public function logout(Request $request): Response
    {
        $request->user()->currentAccessToken()->delete();

        return response()->noContent();
    }

    private function withToken(User $user, Request $request, int $status = 200): JsonResponse
    {
        $device = substr((string) $request->userAgent(), 0, 100) ?: 'app';

        return response()->json([
            'user' => $this->present($user),
            'token' => $user->createToken($device)->plainTextToken,
        ], $status);
    }

    /** @return array<string, mixed> */
    private function present(User $user): array
    {
        return [
            'id' => $user->id,
            'name' => $user->name,
            'phone' => $user->phone,
            'created_at' => $user->created_at?->toIso8601String(),
        ];
    }
}
