# Teryaq API

The backend for the Teryaq app (Laravel 13 + PostgreSQL 17). Everything runs in Docker, so you don't need PHP or Composer on Windows.

## Running it

```sh
docker compose up -d                                   # the server at http://127.0.0.1:8000
docker compose run --rm app composer install           # first time only, or after changing composer.json
docker compose exec app php artisan migrate            # apply new tables
docker compose exec app php artisan test               # tests (in-memory SQLite, they don't touch your data)
docker compose down                                    # stop
```

The database is reachable from Windows at `127.0.0.1:5433`, as user `teryaq` with password `teryaq_dev_password`. That password is for local development only.

## Admin panel (`/admin`)

At **http://127.0.0.1:8000/admin**, built with Filament 5, in Arabic and RTL. You log in with the same phone number and password as in the app, but only on accounts with admin rights:

```sh
docker compose exec app php artisan teryaq:make-admin 09xxxxxxxx   # grant admin rights (--revoke to remove them)
docker compose exec app php artisan teryaq:demo                    # demo data to try the panel (admin: 0999900000 / admin1234)
docker compose exec app php artisan teryaq:demo --clear            # delete the demo data
```

| Section | What it does |
|---|---|
| Dashboard | Today's rides and fares, drivers online now, users, rider satisfaction, how fast requests get accepted, a 14-day chart, pending drivers (approve straight from there), latest rides |
| Live map | Available drivers, drivers on a ride, and waiting requests. Refreshes every 10 seconds |
| Rides | Tabs (in progress, completed, cancelled), filters (status, date, low rating), each ride's details and timeline, and cancelling a ride from the admin side |
| Drivers | Approve, suspend (any ride they hold that hasn't started goes back to the queue), edit car details, each driver's rating, rides and income |
| Users | Search by name or by number in any format, edit, admin rights, suspend with a reason (logs them out of every device and blocks login), create staff accounts |
| Pricing and taxi | The fare and dispatch radius, with a live price preview. New requests use the new prices immediately |

- An admin can't suspend themselves or remove their own admin rights.
- The `intl` extension was added to the Dockerfile because Filament needs it. After pulling changes: `docker compose build app && docker compose up -d`.

## Teryaq Transport (`/api/transit`)

Public endpoints: riders don't need an account to see buses.

| Method | Path | Description |
|---|---|---|
| GET | `/stops/nearby?lat&lng&radius` | nearby stops and the lines that serve them |
| GET | `/stops/{id}` | lines at a stop, live **arrivals** (minutes per vehicle), and departures for intercity lines |
| GET | `/lines` · `/lines/{id}` | all lines / one line: its stops in order, live vehicles, timetable |
| GET | `/plan?from_lat&from_lng&to_lat&to_lng` | **trip planning**: up to 3 options (walk ← ride ← at most one transfer ← walk). Each option has its total time, fare, and steps. Used by the "مواصلات" tab in the directions panel |
| GET | `/cities` · `/trips?from&to&date` | travel between governorates: departure and arrival time, price, seats |
| GET | `/tracker` · POST `/tracker/location` | the device in the vehicle, using the `X-Vehicle-Code` header |

- **Each direction of a line is its own line.** Every stop on a line has "minutes from the first stop".
- **How arrival time is calculated:** the vehicle's position is projected onto the line's route. That tells us how many minutes into the line it is, and the remaining time to a stop is the difference.
- **Trip planning** (`app/Services/Transit/TripPlanner.php`): maximum walk to or from a stop is 1 km, and a transfer allows up to 300 m between stops. Waiting time comes from the nearest live vehicle that can still be caught; otherwise the typical frequency (minibus 6 minutes, bus 10). For intercity lines it comes from the timetable, and the leg to the garage is a taxi. Options slower than walking the whole way, or 20 minutes slower than the best option, are hidden.
- A vehicle that hasn't sent a location for 3 minutes is hidden. A vehicle more than 600 m from its line counts as off its route.
- **Tracking**: from the admin panel (Vehicles ← "رمز التتبع") you issue a code. The driver types it into the app (حسابي ← تتبع مركبة) and their phone sends the location every 10 seconds. Issuing a new code disables the old one.
- Times are Damascus time (`APP_TIMEZONE=Asia/Damascus`).

**Demo data** (approximate stops and times, labelled "تجريبي", not real):
```sh
docker compose exec app php artisan teryaq:transit-demo            # 10 lines, 18 stops, 20 vehicles
docker compose exec -d app php artisan teryaq:transit-simulate     # moves the vehicles (runs in the background)
docker compose restart app                                         # stops the simulation
docker compose exec app php artisan teryaq:transit-demo --clear    # deletes the demo data
```

### Damascus network (`database/data/damascus_transit.json`)

51 lines (each direction counted separately) and 64 stops covering most neighbourhoods: المزة، كفرسوسة، المهاجرين، المالكي، أبو رمانة، ركن الدين، برزة، القابون، جوبر، القصاع، باب توما، الدويلعة، جرمانا، الشاغور، الزاهرة، الميدان، القدم، التضامن، السيدة زينب، دمر، قدسيا، السومرية، عرطوز، and the airport.

```sh
docker compose exec app php artisan teryaq:transit-import damascus --vehicles=1   # load (replaces the previous import and the Damascus demo lines)
docker compose exec app php artisan teryaq:transit-import --clear                 # delete them
python database/data/build_damascus.py                                            # rebuild the file (needs internet)
```

- **Sources:** 11 lines from **OpenStreetMap** with their real street paths (for example مزة جبل – كراجات, سومرية – ثورة, الميدان – سوق الحميدية, المواساة – باب توما, the airport bus). The rest (**40 lines, marked "تقريبي"**) are lines Damascenes know, but their exact stops aren't documented in a source I can rely on. Their path was drawn with OSRM through the stops. **They need checking on the ground.** In the admin panel ← Lines, filter "بحاجة تحقق" shows them.
- Stop coordinates come from OpenStreetMap and Nominatim and were checked by hand. **Fares and times are estimates** (fares 10–40 SYP, times from the route length with an allowance for stops and traffic). Edit them from the panel.
- When there's no route with one transfer, planning searches up to two transfers.
- © OpenStreetMap contributors (ODbL): attribution must stay in the app when the data is used.

## Accounts (`/api/auth`)

The app logs in with a Syrian mobile number and a password. The server accepts the number in any common format, such as `0912345678`, `+963912345678`, or `٠٩١٢٣٤٥٦٧٨`, and stores it as `+963912345678`.

| Method | Path | Description |
|---|---|---|
| POST | `/register` | `name`, `phone`, `password` → `{user, token}` (201) |
| POST | `/login` | `phone`, `password` → `{user, token}` |
| GET | `/me` | needs `Authorization: Bearer <token>` |
| POST | `/logout` | revokes the current token (204) |

- Errors come back in Arabic in the form `{errors: {field: [message]}}` with status 422.
- `register` and `login` are limited to 10 attempts per minute per IP.
- A failed login gives one message for both a wrong number and a wrong password, so nobody can tell which numbers have accounts.

## Teryaq Taxi

All of these require a token. The apps poll every 4–5 seconds for now.

**Rider (`/api/taxi`)**

| Method | Path | Description |
|---|---|---|
| POST | `/quote` | `pickup{lat,lng}`, `dropoff{lat,lng}` → distance, time, and the expected fare |
| POST | `/rides` | order a taxi (`pickup`/`dropoff` with a `label`). The server sets the fare, not the app |
| GET | `/rides/current` | the ride in progress, or a finished one still waiting for a rating |
| POST | `/rides/{id}/cancel` | before the trip starts |
| POST | `/rides/{id}/rate` | `rating` 1–5 plus an optional `comment`, once, after the trip ends |

**Driver (`/api/driver`)**

| Method | Path | Description |
|---|---|---|
| GET/POST | `/` | the driver profile / apply with car details (status `pending`) |
| POST | `/availability` | `online` with `lat`/`lng` |
| POST | `/location` | update the location |
| GET | `/rides/available` | requests within 5 km, nearest first |
| POST | `/rides/{id}/accept` | atomic: only one driver can take the ride |
| POST | `/rides/{id}/arrived` → `start` → `complete` | in this order |
| POST | `/rides/{id}/release` | the driver drops the ride and it goes back to the queue |

- Approving a driver (until there's an admin panel): `docker compose exec app php artisan taxi:approve-driver 0912345678` (`--suspend` to suspend).
- Prices, the dispatch radius, and how long a request waits are in `config/taxi.php`. **The current prices are placeholders**: base 50 + 20 per km + 3 per minute, minimum 100, rounded up to the nearest 5 SYP.
- Distance comes from OSRM. If it's down, the estimate uses the straight-line distance × 1.3.
- A request nobody accepts within 10 minutes is cancelled automatically.
- The rider sees the driver's number only after they accept, and the driver sees the rider's number only after accepting.

## Before launch
- Verify phone numbers by SMS (OTP). There's already a `phone_verified_at` column for it.
- Restrict CORS in `config/cors.php` to Teryaq's domains.
- Use HTTPS, real passwords, and a production server (nginx + php-fpm) instead of `artisan serve`.
- Taxi: real prices, an admin panel for reviewing drivers' papers, WebSocket (Reverb) instead of polling, push notifications (FCM) for drivers, and running the app in the background on drivers' phones.

## Paying rides with Teryaq Bank

- **What it does.** Riders can choose «ترياق بنك» when ordering; the quote's `payment_methods` lists it only when `TERYAQ_BANK_API_KEY` and `TERYAQ_BANK_WEBHOOK_SECRET` are set.
- **At the end of the ride** the API asks the bank for the payment (`App\Services\Payments\TeryaqBank`). The rider pays in the bank app, and the bank's signed webhook (`POST /api/payments/teryaq-bank/webhook`) marks the ride paid.
- **Fallback.** If the bank can't be reached, or the request expires, the rider pays the driver cash.
- **Currency.** Fares are new pounds. `TERYAQ_BANK_MINOR_PER_FARE_UNIT` (default 10000) converts to the bank's units.
