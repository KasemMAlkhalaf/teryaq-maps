"""Teryaq Maps API (Django): taxi, public transport and the staff panel.

Same API, schema and data as the Laravel version it replaces. Settings come from the
environment with the Laravel names (APP_KEY, DB_*, TERYAQ_BANK_*, TAXI_*...), so the
deployment needs no renaming.
"""
import os
import sys
from pathlib import Path

import dj_database_url

BASE_DIR = Path(__file__).resolve().parent.parent
env = os.environ.get
TESTING = "test" in sys.argv


def env_bool(name, default=False):
    return str(env(name, default)).lower() in ("1", "true", "yes", "on")


APP_ENV = env("APP_ENV", "testing" if TESTING else "local")
DEBUG = env_bool("APP_DEBUG", APP_ENV == "local")
APP_KEY = env("APP_KEY") or ("base64:dGVzdC1rZXktdGVzdC1rZXktdGVzdC1rZXktMTIzNDU=" if APP_ENV in ("local", "testing") else "")
if not APP_KEY:
    raise RuntimeError("APP_KEY is required.")
SECRET_KEY = env("DJANGO_SECRET_KEY") or APP_KEY
ALLOWED_HOSTS = [h.strip() for h in env("ALLOWED_HOSTS", "*").split(",") if h.strip()]

# Laravel stored naive timestamps in APP_TIMEZONE (Asia/Damascus, its default here too).
APP_TIMEZONE = env("APP_TIMEZONE", "Asia/Damascus")
USE_TZ = False
TIME_ZONE = APP_TIMEZONE
LANGUAGE_CODE = "ar"
USE_I18N = True

INSTALLED_APPS = [
    "maps.apps.MapsAdminConfig",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "corsheaders",
    "maps",
]
MIDDLEWARE = [
    "corsheaders.middleware.CorsMiddleware",
    "django.middleware.security.SecurityMiddleware",
    "maps.shared.http.StaticAdminFiles",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]
ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
APPEND_SLASH = False
TEMPLATES = [{
    "BACKEND": "django.template.backends.django.DjangoTemplates",
    "DIRS": [BASE_DIR / "maps" / "templates"],
    "APP_DIRS": True,
    "OPTIONS": {"context_processors": [
        "django.template.context_processors.request",
        "django.contrib.auth.context_processors.auth",
        "django.contrib.messages.context_processors.messages",
    ]},
}]

if env("DATABASE_URL"):
    _db = dj_database_url.parse(env("DATABASE_URL"))
else:
    _db = {
        "ENGINE": "django.db.backends.postgresql",
        "HOST": env("DB_HOST", "127.0.0.1"),
        "PORT": env("DB_PORT", "5432"),
        "NAME": env("DB_DATABASE", "teryaq"),
        "USER": env("DB_USERNAME", "teryaq"),
        "PASSWORD": env("DB_PASSWORD", ""),
    }
_db["TEST"] = {"NAME": _db["NAME"] + "_test" if not _db["NAME"].endswith("_test") else _db["NAME"]}
_db["CONN_MAX_AGE"] = 60
_db["CONN_HEALTH_CHECKS"] = True
DATABASES = {"default": _db}
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# Rate-limit counters are shared by every gunicorn worker: kept in the database (no Redis here).
CACHES = {"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}} if TESTING else {
    "default": {"BACKEND": "django.core.cache.backends.db.DatabaseCache", "LOCATION": "django_cache"},
}

AUTH_USER_MODEL = "maps.User"
AUTHENTICATION_BACKENDS = ["maps.staff.PhoneBackend"]
SESSION_ENGINE = "django.contrib.sessions.backends.signed_cookies"
SESSION_COOKIE_NAME = "teryaq_staff"
SESSION_COOKIE_SECURE = env_bool("SESSION_SECURE_COOKIE", False)
SESSION_COOKIE_AGE = 60 * 60 * 12
CSRF_COOKIE_SECURE = SESSION_COOKIE_SECURE
CSRF_TRUSTED_ORIGINS = [o for o in [env("APP_URL", "")] if o.startswith("http")]
if env("TRUSTED_PROXIES"):
    USE_X_FORWARDED_HOST = True
    SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
TRUST_PROXY = bool(env("TRUSTED_PROXIES"))
STATIC_URL = "/static/"
STATIC_ROOT = BASE_DIR / "staticfiles"

# Laravel's config/cors.php: any origin may call /api/*.
CORS_ALLOW_ALL_ORIGINS = True
CORS_URLS_REGEX = r"^/api/.*$"

# config/taxi.php (placeholder tariff until launch; staff change it in the panel).
TAXI = {
    "fare": {
        "currency": "ل.س",
        "base": int(env("TAXI_FARE_BASE", "50")),
        "per_km": int(env("TAXI_FARE_PER_KM", "20")),
        "per_minute": int(env("TAXI_FARE_PER_MINUTE", "3")),
        "minimum": int(env("TAXI_FARE_MINIMUM", "100")),
        "round_to": 5,
    },
    "dispatch_radius_m": 5000,
    "request_ttl_minutes": 10,
    "driver_location_ttl_seconds": 120,
    "city_speed_kmh": 25,
    "osrm_url": env("TAXI_OSRM_URL", "https://routing.openstreetmap.de/routed-car"),
}

# Teryaq Taxi is a merchant of Teryaq Bank (config/services.php).
TERYAQ_BANK = {
    "url": env("TERYAQ_BANK_URL", "http://host.docker.internal:8200"),
    "api_key": env("TERYAQ_BANK_API_KEY"),
    "webhook_secret": env("TERYAQ_BANK_WEBHOOK_SECRET"),
    "timeout": int(env("TERYAQ_BANK_TIMEOUT", "8")),
    # Fares are new pounds; the bank keeps old-pound minor units (1 new = 10,000 minor).
    "minor_per_fare_unit": int(env("TERYAQ_BANK_MINOR_PER_FARE_UNIT", "10000")),
}

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "handlers": {"console": {"class": "logging.StreamHandler"}},
    "root": {"handlers": ["console"], "level": env("LOG_LEVEL", "INFO").upper()},
    "loggers": {
        "django.request": {"level": "CRITICAL" if TESTING and not env("TEST_LOGS") else "ERROR"},
        "maps": {"level": "CRITICAL" if TESTING and not env("TEST_LOGS") else env("LOG_LEVEL", "INFO").upper()},
    },
}
