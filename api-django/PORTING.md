# Teryaq Maps: Laravel → Django port

Live on Django since 2026-12-23 (the Laravel code is under the git tag `laravel-final`; the old server image is tagged
`teryaq/maps-api:laravel` for a rollback). Same rules as the bank and market ports:

- Same API: paths under /api, JSON shapes and key order, escaped unicode and slashes, PHP-style numbers and
  rounding, error codes and Arabic messages, status codes, the shared `throttle:N,1` counter and its headers.
  The Flutter app did not change.
- Same database: maps/sql/schema.sql is the live schema; models are managed=False. `python manage.py boot`
  adopts a Laravel-made database (`migrate maps 0001 --fake`), then adds Django's own tables and the cache table.
- Same tokens and passwords (Sanctum "id|secret", bcrypt), naive timestamps in APP_TIMEZONE (Asia/Damascus live).
  The demo-bus clock stays in Laravel's `cache` table, in PHP's serialized form.

Layout: accounts.py (register, login), taxi.py (quotes, rides, drivers, Teryaq Pay and its webhook),
transit.py (stops, lines, trips, the trip planner, bus trackers), network.py (the demo network and its buses,
the Damascus import), demo.py (the demo seeder). staff.py is the staff panel that replaced Filament: Django admin
at /admin with a dashboard, a live map, taxi settings and the per-row buttons (approve, suspend, cancel, tracker).

Commands: boot, teryaq_demo, transit_demo, transit_import, transit_simulate (the worker), approve_driver,
make_admin, demo_reset (nightly, scripts/reset-demo.sh).

Tests: `DB_PORT=5440 DB_USERNAME=postgres DB_DATABASE=maps_dev python manage.py test maps` (a scratch Postgres).
The Laravel server image and this one were run side by side on two copies of the live database: 89 requests
(auth, transit, the planner, a full taxi ride from request to rating, errors, throttling) gave identical answers.
