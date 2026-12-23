"""Teryaq Taxi: the rider's and the driver's side, fares, and Teryaq Bank payments."""
import json
import logging
import math
import re

import requests
from django.conf import settings

from .models import Driver, Ride, RideMessage, Setting, stamped_update
from .shared import crypto
from .shared.clock import now, timestamp
from .shared.errors import HttpError
from .shared.geo import city_eta, distance
from .shared.http import boolean, endpoint, header, inputs, route
from .shared.php import php_round, respond
from .shared.validation import validate

log = logging.getLogger("maps")

# ------------------------------------------------------------------ rules
LAT, LNG = "between:32.2,37.4", "between:35.6,42.5"  # Syria, with a little margin


def point(prefix=""):
    return {f"{prefix}lat": ["required", "numeric", LAT], f"{prefix}lng": ["required", "numeric", LNG]}


def trip(labels=False):
    rules = {"pickup": ["required", "array"], "dropoff": ["required", "array"], **point("pickup."), **point("dropoff.")}
    if labels:
        rules["pickup.label"] = ["required", "string", "max:200"]
        rules["dropoff.label"] = ["required", "string", "max:200"]
    return rules


OUTSIDE = "الخدمة متاحة داخل سوريا فقط."
PICK = "حدد نقطة الانطلاق والوجهة."
MESSAGES = {
    "*.required": PICK,
    "*.*.required": PICK,
    "pickup.lat.between": OUTSIDE, "pickup.lng.between": OUTSIDE,
    "dropoff.lat.between": OUTSIDE, "dropoff.lng.between": OUTSIDE,
    "lat.between": OUTSIDE, "lng.between": OUTSIDE,
    "lat.required": "موقعك غير معروف.", "lng.required": "موقعك غير معروف.",
}


# --------------------------------------------------------------- estimator
def fare_for(meters, seconds):
    f = Setting.fare()
    raw = f["base"] + f["per_km"] * meters / 1000 + f["per_minute"] * seconds / 60
    step = max(1, int(f["round_to"]))
    return int(max(f["minimum"], math.ceil(raw / step) * step))


def _route(from_lat, from_lng, to_lat, to_lng):
    """Road meters and seconds from OSRM, or a straight-line guess when it is down."""
    try:
        url = "%s/route/v1/driving/%.6f,%.6f;%.6f,%.6f" % (
            settings.TAXI["osrm_url"].rstrip("/"), from_lng, from_lat, to_lng, to_lat)
        resp = requests.get(url, params={"overview": "false"}, timeout=5, headers={"User-Agent": "Teryaq/1.0"})
        routes = resp.json().get("routes") if resp.ok else None
        if routes:
            return int(php_round(routes[0]["distance"])), int(php_round(routes[0]["duration"]))
    except Exception:  # noqa: BLE001 - any failure falls back to the estimate
        pass
    straight = distance(from_lat, from_lng, to_lat, to_lng)
    return int(php_round(straight * 1.3)), city_eta(straight)


def estimate(data):
    meters, seconds = _route(float(data["pickup"]["lat"]), float(data["pickup"]["lng"]),
                             float(data["dropoff"]["lat"]), float(data["dropoff"]["lng"]))
    return {"distance_m": meters, "duration_s": seconds, "fare": fare_for(meters, seconds),
            "currency": settings.TAXI["fare"]["currency"]}


# ------------------------------------------------------------ Teryaq Bank
def bank_enabled():
    return bool(settings.TERYAQ_BANK["api_key"]) and bool(settings.TERYAQ_BANK["webhook_secret"])


def amount_minor(fare):
    return int(fare) * int(settings.TERYAQ_BANK["minor_per_fare_unit"])


def request_payment(ride):
    """Asks the bank for this ride's payment; True when the request exists."""
    cfg = settings.TERYAQ_BANK
    try:
        resp = requests.post(
            str(cfg["url"]).rstrip("/") + "/api/v1/merchant-api/payments",
            json={
                "amount_minor": amount_minor(ride.fare),
                "reference": f"RIDE-{ride.id}",
                "description": f"رحلة ترياق تاكسي: {ride.pickup_label} ← {ride.dropoff_label}",
                "expires_in_minutes": 60,
            },
            headers={"Authorization": f"Bearer {cfg['api_key']}", "Accept": "application/json",
                     "Idempotency-Key": f"teryaq-ride-{ride.id}"},
            timeout=cfg["timeout"],
        )
    except requests.RequestException as exc:
        log.warning("Teryaq Bank unreachable for ride %s: %s", ride.id, exc)
        return False
    if not 200 <= resp.status_code < 300:
        log.warning("Teryaq Bank refused ride %s: HTTP %s %s", ride.id, resp.status_code, resp.text)
        return False
    try:
        reference = (resp.json().get("data") or {}).get("id")
    except ValueError:
        reference = None
    ride.change(payment_status="pending", payment_reference=reference)
    return True


def verify_signature(value, body):
    """`Teryaq-Signature: t={unix},v1=HMAC-SHA256(secret, "{t}.{body}")`, at most 5 minutes old."""
    secret = str(settings.TERYAQ_BANK["webhook_secret"] or "")
    m = re.fullmatch(r"t=(\d+),v1=([0-9a-f]{64})\n?", value or "")
    if not secret or m is None:
        return False
    if abs(int(timestamp()) - int(m.group(1))) > 300:
        return False
    return crypto.equals(crypto.hmac_with(secret, m.group(1) + "." + body), m.group(2))


@endpoint(throttle=120)
def webhook(request):
    body = request.body.decode("utf-8", "replace")
    if not verify_signature(header(request, "Teryaq-Signature"), body):
        return respond({"message": "Invalid signature."}, 400)
    try:
        event = json.loads(body) or {}
    except ValueError:
        event = {}
    if not isinstance(event, dict):
        event = {}
    data = event.get("data") if isinstance(event.get("data"), dict) else {}
    ride = Ride.objects.filter(payment_reference=str(data.get("id") or "")).first()
    if ride is None:
        return respond({"received": True})  # another app's payment
    kind = event.get("type")
    if kind == "payment.succeeded":
        if int(data.get("amount_minor") or 0) != amount_minor(ride.fare):
            raise HttpError(422, "Amount does not match the fare.")
        ride.change(payment_status="paid")
    elif kind in ("payment.expired", "payment.cancelled") and ride.payment_status == "pending":
        # Unpaid in time: the rider owes the driver cash instead.
        ride.change(payment_status="failed")
    return respond({"received": True})


# ------------------------------------------------------------------ riders
def _with_driver(qs):
    return qs.select_related("driver__user")


@endpoint(auth=True, throttle=120)
def quote(request):
    data = inputs(request)
    validate(data, trip(), MESSAGES)
    return respond({"quote": {**estimate(data), "payment_methods": ["cash", "teryaq_pay"] if bank_enabled() else ["cash"]}})


@endpoint(auth=True, throttle=120)
def store(request):
    data = inputs(request)
    validate(data, {**trip(labels=True), "payment_method": ["nullable", "in:cash,teryaq_pay"]}, MESSAGES)
    user = request.api_user
    method = data.get("payment_method") or "cash"
    if method == "teryaq_pay" and not bank_enabled():
        raise HttpError(422, "الدفع بترياق بنك غير متاح حالياً. اختر الدفع نقداً.")
    Ride.expire_stale()
    if Ride.objects.filter(rider_id=user.id, status__in=Ride.ACTIVE).exists():
        raise HttpError(409, "عندك طلب تكسي جاري. ألغيه أولاً لتطلب غيره.")
    est = estimate(data)
    ride = Ride.objects.create(
        rider_id=user.id, status=Ride.REQUESTED,
        pickup_lat=float(data["pickup"]["lat"]), pickup_lng=float(data["pickup"]["lng"]), pickup_label=data["pickup"]["label"],
        dropoff_lat=float(data["dropoff"]["lat"]), dropoff_lng=float(data["dropoff"]["lng"]), dropoff_label=data["dropoff"]["label"],
        distance_m=est["distance_m"], duration_s=est["duration_s"], fare=est["fare"], payment_method=method,
    )
    return respond({"ride": _with_driver(Ride.objects).get(pk=ride.pk).rider_json()}, 201)


@endpoint(auth=True, throttle=120)
def current(request):
    """The ride in progress, or one that just ended and still wants a rating."""
    from datetime import timedelta
    Ride.expire_stale()
    uid = request.api_user.id
    ride = (_with_driver(Ride.objects).filter(rider_id=uid, status__in=Ride.ACTIVE).order_by("-id").first()
            or _with_driver(Ride.objects).filter(rider_id=uid, status=Ride.COMPLETED, rating__isnull=True,
                                                 completed_at__gt=now() - timedelta(minutes=30)).order_by("-id").first())
    return respond({"ride": ride.rider_json() if ride else None})


def _own(request, ride):
    # 404 rather than 403, so ride ids can't be probed.
    if ride.rider_id != request.api_user.id:
        raise HttpError(404, "")


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def show(request, ride):
    _own(request, ride)
    return respond({"ride": ride.rider_json()})


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def cancel(request, ride):
    _own(request, ride)
    if ride.status not in (Ride.REQUESTED, Ride.ACCEPTED, Ride.ARRIVED):
        raise HttpError(409, "ما فيك تلغي رحلة بلشت أو خلصت.")
    ride.change(status=Ride.CANCELLED, cancelled_at=now(), cancelled_by="rider")
    return respond({"ride": ride.rider_json()})


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def rate(request, ride):
    _own(request, ride)
    data = inputs(request)
    validate(data, {"rating": ["required", "integer", "between:1,5"], "comment": ["nullable", "string", "max:500"]}, {
        "rating.*": "اختر تقييمًا من 1 إلى 5 نجوم.",
        "comment.max": "التعليق طويل كتير (500 حرف كحد أقصى).",
    })
    if ride.status != Ride.COMPLETED or not ride.driver_id:
        raise HttpError(409, "بتقدر تقيّم الرحلة بس بعد ما تخلص.")
    if ride.rating is not None:
        raise HttpError(409, "قيّمت هالرحلة من قبل.")
    ride.change(rating=int(float(data["rating"])), rating_comment=data.get("comment"))
    return respond({"ride": ride.rider_json()})


# ------------------------------------------------------------------ chat
def _side(request, ride):
    """Which side of the ride the caller is on; 404 for anyone else (no probing)."""
    user = request.api_user
    if ride.rider_id == user.id:
        return RideMessage.RIDER
    if ride.driver_id and Driver.objects.filter(id=ride.driver_id, user_id=user.id).exists():
        return RideMessage.DRIVER
    raise HttpError(404, "")


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def messages_list(request, ride):
    """The ride's chat, oldest first; ?after=<id> returns only newer ones. Opening it marks
    the other side's messages as read."""
    me = _side(request, ride)
    data = inputs(request)
    validate(data, {"after": ["nullable", "integer", "min:0"]}, {"after.*": "رقم الرسالة غير صحيح."})
    qs = RideMessage.objects.filter(ride_id=ride.id)
    if data.get("after") is not None:
        qs = qs.filter(id__gt=int(float(data["after"])))
    rows = list(qs.order_by("id")[:200])
    RideMessage.objects.filter(ride_id=ride.id, read_at__isnull=True).exclude(sender=me).update(read_at=now())
    return respond({
        "messages": [m.json(me) for m in rows],
        "open": ride.chat_open,
        "quick_replies": RideMessage.QUICK_REPLIES,
    })


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def messages_send(request, ride):
    me = _side(request, ride)
    data = inputs(request)
    validate(data, {"body": ["required", "string", "max:500"]}, {
        "body.required": "اكتب رسالة.",
        "body.string": "اكتب رسالة.",
        "body.max": "الرسالة طويلة كتير (500 حرف كحد أقصى).",
    })
    if not ride.chat_open:
        raise HttpError(409, "المحادثة متاحة بس من وقت ما يقبل السائق لحد آخر الرحلة.")
    message = RideMessage.objects.create(ride_id=ride.id, sender=me, body=data["body"], created_at=now())
    return respond({"message": message.json(me)}, 201)


# ------------------------------------------------------------------ drivers
def _driver_of(request):
    """Always read fresh: approval and status change outside this request."""
    return Driver.objects.filter(user_id=request.api_user.id).first()


def _approved(request):
    driver = _driver_of(request)
    if driver is None:
        raise HttpError(403, "سجّل كسائق أولاً.")
    if not driver.is_approved():
        raise HttpError(403, "حسابك كسائق لسا قيد المراجعة.")
    return driver


def _own_ride(request, ride):
    driver = _approved(request)
    if ride.driver_id != driver.id:
        raise HttpError(404, "")
    return driver


def present_driver(driver):
    if driver is None:
        return None
    return {
        "status": driver.status, "company": driver.company, "vehicle_make": driver.vehicle_make,
        "vehicle_model": driver.vehicle_model, "vehicle_color": driver.vehicle_color,
        "plate_number": driver.plate_number, "is_online": driver.is_online, "rating": driver.rating_summary(),
    }


def _ride_response(ride, driver):
    ride = Ride.objects.select_related("rider").get(pk=ride.pk)
    return respond({"ride": ride.driver_json(driver)})


def _fix(data):
    return {"lat": float(data["lat"]), "lng": float(data["lng"]), "location_updated_at": now()}


@endpoint(auth=True, throttle=120)
def driver_show(request):
    return respond({"driver": present_driver(_driver_of(request))})


@endpoint(auth=True, throttle=120)
def driver_register(request):
    """Apply to drive; staff approve after checking the papers."""
    if _driver_of(request):
        raise HttpError(409, "أنت مسجّل كسائق من قبل.")
    data = inputs(request)
    validate(data, {
        "company": ["nullable", "string", "max:100"],
        "vehicle_make": ["required", "string", "max:50"],
        "vehicle_model": ["required", "string", "max:50"],
        "vehicle_color": ["required", "string", "max:30"],
        "plate_number": ["required", "string", "max:30", "unique:drivers,plate_number"],
    }, {
        "vehicle_make.required": "اكتب نوع السيارة.",
        "vehicle_model.required": "اكتب موديل السيارة.",
        "vehicle_color.required": "اكتب لون السيارة.",
        "plate_number.required": "اكتب رقم اللوحة.",
        "plate_number.unique": "هاللوحة مسجّلة لسائق تاني.",
        "*.max": "النص طويل كتير.",
    })
    driver = Driver.objects.create(
        user_id=request.api_user.id, company=data.get("company"), vehicle_make=data["vehicle_make"],
        vehicle_model=data["vehicle_model"], vehicle_color=data["vehicle_color"], plate_number=data["plate_number"])
    return respond({"driver": present_driver(Driver.objects.get(pk=driver.pk))}, 201)


@endpoint(auth=True, throttle=120)
def availability(request):
    """Go online (with the current location) or offline."""
    driver = _approved(request)
    online = boolean(request, "online")
    fields = {"is_online": online}
    if online:
        data = inputs(request)
        validate(data, point(), MESSAGES)
        fields.update(_fix(data))
    driver.change(**fields)
    return respond({"driver": present_driver(driver)})


@endpoint(auth=True, throttle=120)
def location(request):
    driver = _approved(request)
    data = inputs(request)
    validate(data, point(), MESSAGES)
    driver.change(**_fix(data))
    return respond({"ok": True})


@endpoint(auth=True, throttle=120)
def available(request):
    """Open requests near the driver, nearest pickup first."""
    driver = _approved(request)
    Ride.expire_stale()
    if not driver.is_available() or driver.current_ride():
        return respond({"rides": []})
    radius = int(Setting.taxi("dispatch_radius_m"))
    d_lat = radius / 111000
    d_lng = radius / (111000 * math.cos(math.radians(driver.lat)))
    rides = (Ride.objects.select_related("rider").filter(status=Ride.REQUESTED)
             .exclude(rider_id=driver.user_id)
             .filter(pickup_lat__range=(driver.lat - d_lat, driver.lat + d_lat),
                     pickup_lng__range=(driver.lng - d_lng, driver.lng + d_lng)))
    found = [r.driver_json(driver) for r in rides]
    found = sorted((r for r in found if r["distance_to_pickup_m"] <= radius), key=lambda r: r["distance_to_pickup_m"])
    return respond({"rides": found[:20]})


@endpoint(auth=True, throttle=120)
def driver_current(request):
    driver = _approved(request)
    ride = driver.current_ride()
    return respond({"ride": ride.driver_json(driver) if ride else None})


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def accept(request, ride):
    driver = _approved(request)
    if not driver.is_available():
        raise HttpError(409, "شغّل وضع الاستقبال وفعّل الموقع لتقبل الطلبات.")
    if driver.current_ride():
        raise HttpError(409, "عندك رحلة جارية. خلّصها أولاً.")
    if ride.rider_id == driver.user_id:
        raise HttpError(409, "ما فيك تقبل طلبك أنت.")
    # Atomic: two drivers tapping at once can't both get the ride.
    taken = stamped_update(Ride.objects.filter(pk=ride.pk, status=Ride.REQUESTED, driver_id__isnull=True),
                           status=Ride.ACCEPTED, driver_id=driver.id, accepted_at=now())
    if not taken:
        raise HttpError(409, "الطلب أخدو سائق تاني أو انلغى.")
    return _ride_response(ride, driver)


def _advance(request, ride, start, to, stamp):
    driver = _own_ride(request, ride)
    if ride.status != start:
        raise HttpError(409, "حالة الرحلة تغيّرت. حدّث الصفحة.")
    ride.change(status=to, **{stamp: now()})
    return _ride_response(ride, driver)


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def arrived(request, ride):
    return _advance(request, ride, Ride.ACCEPTED, Ride.ARRIVED, "arrived_at")


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def start(request, ride):
    return _advance(request, ride, Ride.ARRIVED, Ride.IN_PROGRESS, "started_at")


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def complete(request, ride):
    response = _advance(request, ride, Ride.IN_PROGRESS, Ride.COMPLETED, "completed_at")
    ride = Ride.objects.select_related("rider").get(pk=ride.pk)
    # Wallet rides: ask the bank now that the fare is final; if it can't be reached the rider pays cash.
    if ride.payment_method == "teryaq_pay" and ride.payment_status is None:
        if not request_payment(ride):
            ride.change(payment_status="failed")
        ride = Ride.objects.select_related("rider").get(pk=ride.pk)
        return respond({"ride": ride.driver_json(_own_ride(request, ride))})
    return response


@endpoint(auth=True, throttle=120, bind={"ride": Ride})
def release(request, ride):
    """The driver drops the ride before the trip starts; it goes back to the queue."""
    _own_ride(request, ride)
    if ride.status not in (Ride.ACCEPTED, Ride.ARRIVED):
        raise HttpError(409, "ما فيك تترك رحلة بلشت.")
    # created_at = now gives other drivers the full window to pick it up.
    ride.change(status=Ride.REQUESTED, driver_id=None, accepted_at=None, arrived_at=None, created_at=now())
    return respond({"ride": None})
