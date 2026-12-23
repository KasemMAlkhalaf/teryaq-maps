"""Laravel's `throttle:N,1`: one counter per signed-in user (or per IP), shared by every
throttled route, a window that starts at the first hit, and the X-RateLimit-* headers."""
import hashlib

from django.core.cache import cache

from .clock import timestamp
from .errors import TooManyAttempts


def client_ip(request):
    from django.conf import settings

    if settings.TRUST_PROXY:
        fwd = request.META.get("HTTP_X_FORWARDED_FOR")
        if fwd:
            return fwd.split(",")[0].strip()
    return request.META.get("REMOTE_ADDR") or ""


def signature(request):
    user = getattr(request, "api_user", None)
    raw = str(user.id) if user is not None else f"{request.get_host().split(':')[0]}|{client_ip(request)}"
    return hashlib.sha1(raw.encode()).hexdigest()


def hit(request, max_attempts, decay=60):
    key = "throttle:" + signature(request)
    now = int(timestamp())
    if (cache.get(key) or 0) >= max_attempts:
        available_at = cache.get(key + ":timer")
        if available_at is not None and available_at > now:
            retry = available_at - now
            raise TooManyAttempts(headers={
                "Retry-After": retry, "X-RateLimit-Reset": available_at,
                "X-RateLimit-Limit": max_attempts, "X-RateLimit-Remaining": 0,
            })
        cache.delete(key)
    timer = cache.get(key + ":timer")
    if timer is None or timer <= now:
        cache.set(key + ":timer", now + decay, decay)
        cache.set(key, 0, decay)
    try:
        hits = cache.incr(key)
    except ValueError:
        cache.set(key, 1, decay)
        hits = 1
    return {"X-RateLimit-Limit": max_attempts, "X-RateLimit-Remaining": max(0, max_attempts - hits)}
