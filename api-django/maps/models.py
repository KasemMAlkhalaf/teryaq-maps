"""The Laravel tables, as they are (managed=False: the schema lives in sql/schema.sql)."""
import json
import re
import secrets
from datetime import timedelta

from django.conf import settings
from django.contrib.auth.base_user import AbstractBaseUser, BaseUserManager
from django.db import models
from django.db.models import Avg, Count

from .shared import crypto
from .shared.clock import iso, now
from .shared.geo import city_eta, distance
from .shared.php import compact, php_round


class LatLng(models.FloatField):
    """numeric(10,7) columns, read as floats like Laravel's 'float' cast."""

    def from_db_value(self, value, expression, connection):
        return None if value is None else float(value)


class Json(models.TextField):
    """A `json` column (Laravel's array/json casts); written the way json_encode writes it."""

    def from_db_value(self, value, expression, connection):
        if value is None or not isinstance(value, str):
            return value
        return json.loads(value)

    def to_python(self, value):
        if isinstance(value, str):
            try:
                return json.loads(value)
            except ValueError:
                return value
        return value

    def get_prep_value(self, value):
        return None if value is None else compact(value)

    def value_to_string(self, obj):
        return compact(self.value_from_object(obj))


class Stamped(models.Model):
    """Eloquent timestamps: created_at on insert, updated_at on every save."""
    created_at = models.DateTimeField(null=True, blank=True)
    updated_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        abstract = True

    def save(self, *args, **kwargs):
        t = now()
        if self._state.adding and self.created_at is None:
            self.created_at = t
        self.updated_at = t
        if kwargs.get("update_fields") is not None:
            kwargs["update_fields"] = list(set(kwargs["update_fields"]) | {"updated_at"})
        super().save(*args, **kwargs)

    def change(self, **fields):
        """$model->update([...]): only these columns (plus updated_at)."""
        for k, v in fields.items():
            setattr(self, k, v)
        self.save(update_fields=list(fields))
        return self


def stamped_update(queryset, **fields):
    """Eloquent's builder update(): sets updated_at too."""
    return queryset.update(updated_at=now(), **fields)


# ------------------------------------------------------------------ accounts
class UserManager(BaseUserManager):
    def get_by_natural_key(self, phone):
        return self.get(phone=phone)


class User(AbstractBaseUser, Stamped):
    id = models.BigAutoField(primary_key=True)
    name = models.CharField("الاسم", max_length=255)
    phone = models.CharField("رقم الموبايل", max_length=20, unique=True)
    phone_verified_at = models.DateTimeField(null=True, blank=True)
    password = models.CharField("كلمة المرور", max_length=255)
    remember_token = models.CharField(max_length=100, null=True, blank=True)
    is_admin = models.BooleanField("مدير بلوحة التحكم", default=False)
    suspended_at = models.DateTimeField("موقوف منذ", null=True, blank=True)
    suspension_reason = models.CharField("سبب الإيقاف", max_length=255, null=True, blank=True)
    last_login = None

    USERNAME_FIELD = "phone"
    REQUIRED_FIELDS = ["name"]
    objects = UserManager()

    class Meta:
        managed = False
        db_table = "users"
        verbose_name = "مستخدم"
        verbose_name_plural = "المستخدمون"

    def __str__(self):
        return self.name

    def set_password(self, raw):
        self.password = crypto.hash_password(raw)
        self._password = raw

    def check_password(self, raw):
        return crypto.check_password(raw, self.password)

    def is_suspended(self):
        return self.suspended_at is not None

    # Django admin: only active admins get in (canAccessPanel).
    @property
    def is_active(self):
        return not self.is_suspended()

    @property
    def is_staff(self):
        return self.is_admin and not self.is_suspended()

    is_superuser = is_staff

    def has_perm(self, perm, obj=None):
        return self.is_staff

    def has_perms(self, perms, obj=None):
        return self.is_staff

    def has_module_perms(self, app_label):
        return self.is_staff

    def suspend(self, reason=None):
        """Blocks the account and signs it out of every device."""
        self.change(suspended_at=now(), suspension_reason=reason)
        PersonalAccessToken.objects.filter(tokenable_type=PersonalAccessToken.USER_TYPE, tokenable_id=self.id).delete()
        driver = Driver.objects.filter(user_id=self.id).first()
        if driver is not None:
            driver.change(is_online=False)

    def unsuspend(self):
        self.change(suspended_at=None, suspension_reason=None)


class PersonalAccessToken(Stamped):
    USER_TYPE = "App\\Models\\User"
    id = models.BigAutoField(primary_key=True)
    tokenable_type = models.CharField(max_length=255)
    tokenable_id = models.BigIntegerField()
    name = models.TextField()
    token = models.CharField(max_length=64, unique=True)
    abilities = models.TextField(null=True)
    last_used_at = models.DateTimeField(null=True)
    expires_at = models.DateTimeField(null=True)

    class Meta:
        managed = False
        db_table = "personal_access_tokens"


class Setting(Stamped):
    """Key/value settings edited in the panel; reads fall back to settings.TAXI."""
    key = models.CharField(max_length=255, primary_key=True)
    value = Json()

    class Meta:
        managed = False
        db_table = "settings"

    @classmethod
    def get(cls, key, default=None):
        row = cls.objects.filter(key=key).first()
        return row.value if row is not None else default

    @classmethod
    def put(cls, key, value):
        row = cls.objects.filter(key=key).first()
        if row is None:
            cls.objects.create(key=key, value=value)
        else:
            row.change(value=value)

    @classmethod
    def taxi(cls, key):
        return cls.get(f"taxi.{key}", settings.TAXI[key])

    @classmethod
    def fare(cls):
        config = dict(settings.TAXI["fare"])
        saved = cls.get("taxi.fare", {}) or {}
        if isinstance(saved, dict):
            config.update({k: v for k, v in saved.items() if k in config})
        return config


class LaravelCache(models.Model):
    """Laravel's database cache table: only the demo buses' clock lives here."""
    key = models.CharField(max_length=255, primary_key=True)
    value = models.TextField()
    expiration = models.BigIntegerField()

    class Meta:
        managed = False
        db_table = "cache"

    PREFIX = "teryaq-cache-"

    @classmethod
    def get_float(cls, key, default=0.0):
        row = cls.objects.filter(key=cls.PREFIX + key).first()
        if row is None:
            return default
        m = re.fullmatch(r"[di]:([^;]+);", row.value)
        return float(m.group(1)) if m else default

    @classmethod
    def forever(cls, key, value):
        """PHP serialize() of a float, kept for ten years (Cache::forever)."""
        import time
        text = repr(float(value))
        cls.objects.update_or_create(key=cls.PREFIX + key, defaults={
            "value": f"d:{text};", "expiration": int(time.time()) + 315360000})

    @classmethod
    def forget(cls, key):
        cls.objects.filter(key=cls.PREFIX + key).delete()


# ---------------------------------------------------------------------- taxi
class Driver(Stamped):
    PENDING, APPROVED, SUSPENDED = "pending", "approved", "suspended"
    STATUS_LABELS = {PENDING: "بانتظار الموافقة", APPROVED: "معتمد", SUSPENDED: "موقوف"}

    id = models.BigAutoField(primary_key=True)
    user = models.OneToOneField(User, models.DO_NOTHING, related_name="driver", verbose_name="المستخدم")
    company = models.CharField("الشركة", max_length=100, null=True, blank=True)
    vehicle_make = models.CharField("نوع السيارة", max_length=50)
    vehicle_model = models.CharField("الموديل", max_length=50)
    vehicle_color = models.CharField("اللون", max_length=30)
    plate_number = models.CharField("رقم اللوحة", max_length=30, unique=True)
    status = models.CharField("الحالة", max_length=20, default=PENDING, choices=list(STATUS_LABELS.items()))
    approved_at = models.DateTimeField("تاريخ الموافقة", null=True, blank=True)
    is_online = models.BooleanField("متصل", default=False)
    lat = LatLng(null=True, blank=True)
    lng = LatLng(null=True, blank=True)
    location_updated_at = models.DateTimeField("آخر موقع", null=True, blank=True)

    class Meta:
        managed = False
        db_table = "drivers"
        verbose_name = "سائق"
        verbose_name_plural = "السائقون"

    def __str__(self):
        return f"{self.user.name} ({self.plate_number})"

    def approve(self):
        self.change(status=self.APPROVED, approved_at=now())

    def suspend(self):
        """Takes the driver off the road; a ride they hold goes back to the queue."""
        self.change(status=self.SUSPENDED, is_online=False)
        ride = self.current_ride()
        if ride is not None and ride.status != Ride.IN_PROGRESS:
            ride.change(status=Ride.REQUESTED, driver_id=None, accepted_at=None, arrived_at=None, created_at=now())

    def is_live(self):
        ttl = settings.TAXI["driver_location_ttl_seconds"]
        return bool(self.is_online and self.location_updated_at is not None
                    and self.location_updated_at > now() - timedelta(seconds=ttl))

    def is_approved(self):
        return self.status == self.APPROVED

    def is_available(self):
        return self.is_approved() and self.is_live()

    def current_ride(self):
        return Ride.objects.filter(driver_id=self.id, status__in=Ride.DRIVER_ACTIVE).order_by("-id").first()

    def rating_summary(self):
        row = Ride.objects.filter(driver_id=self.id, rating__isnull=False).aggregate(average=Avg("rating"), count=Count("id"))
        return {
            "average": php_round(float(row["average"]), 1) if row["count"] else None,
            "count": int(row["count"]),
        }


class Ride(Stamped):
    REQUESTED, ACCEPTED, ARRIVED = "requested", "accepted", "arrived"
    IN_PROGRESS, COMPLETED, CANCELLED = "in_progress", "completed", "cancelled"
    STATUS_LABELS = {
        REQUESTED: "بانتظار سائق", ACCEPTED: "السائق بالطريق", ARRIVED: "السائق وصل",
        IN_PROGRESS: "بالرحلة", COMPLETED: "مكتملة", CANCELLED: "ملغاة",
    }
    CANCELLED_BY_LABELS = {"rider": "الراكب", "timeout": "ما قبلها حدا", "admin": "الإدارة"}
    ACTIVE = [REQUESTED, ACCEPTED, ARRIVED, IN_PROGRESS]
    DRIVER_ACTIVE = [ACCEPTED, ARRIVED, IN_PROGRESS]
    PAYMENT_LABELS = {
        "cash": "نقداً للسائق",
        "pending": "بانتظار الدفع من ترياق بنك",
        "paid": "مدفوعة من ترياق بنك",
        "failed": "لم تُدفع من المحفظة: الدفع نقداً",
    }

    id = models.BigAutoField(primary_key=True)
    rider = models.ForeignKey(User, models.DO_NOTHING, related_name="rides", verbose_name="الراكب")
    driver = models.ForeignKey(Driver, models.DO_NOTHING, null=True, blank=True, related_name="rides", verbose_name="السائق")
    status = models.CharField("الحالة", max_length=20, default=REQUESTED, choices=list(STATUS_LABELS.items()))
    pickup_lat = LatLng()
    pickup_lng = LatLng()
    pickup_label = models.CharField("من", max_length=200)
    dropoff_lat = LatLng()
    dropoff_lng = LatLng()
    dropoff_label = models.CharField("إلى", max_length=200)
    distance_m = models.IntegerField("المسافة (م)")
    duration_s = models.IntegerField("المدة (ث)")
    fare = models.IntegerField("الأجرة")
    accepted_at = models.DateTimeField("قبول", null=True, blank=True)
    arrived_at = models.DateTimeField("وصول السائق", null=True, blank=True)
    started_at = models.DateTimeField("بداية الرحلة", null=True, blank=True)
    completed_at = models.DateTimeField("نهاية الرحلة", null=True, blank=True)
    cancelled_at = models.DateTimeField("الإلغاء", null=True, blank=True)
    cancelled_by = models.CharField("ألغاها", max_length=20, null=True, blank=True, choices=list(CANCELLED_BY_LABELS.items()))
    rating = models.SmallIntegerField("التقييم", null=True, blank=True)
    rating_comment = models.CharField("تعليق التقييم", max_length=500, null=True, blank=True)
    payment_method = models.CharField("طريقة الدفع", max_length=20, default="cash")
    payment_status = models.CharField("حالة الدفع", max_length=20, null=True, blank=True)
    payment_reference = models.CharField("مرجع الدفع", max_length=40, null=True, blank=True)

    class Meta:
        managed = False
        db_table = "rides"
        verbose_name = "رحلة"
        verbose_name_plural = "الرحلات"

    def __str__(self):
        return f"#{self.id} {self.pickup_label} ← {self.dropoff_label}"

    def is_active(self):
        return self.status in self.ACTIVE

    def cancel_by_admin(self):
        self.change(status=self.CANCELLED, cancelled_at=now(), cancelled_by="admin")

    @classmethod
    def expire_stale(cls):
        """Cancels requests that no driver picked up in time."""
        ttl = int(Setting.taxi("request_ttl_minutes"))
        stamped_update(cls.objects.filter(status=cls.REQUESTED, created_at__lt=now() - timedelta(minutes=ttl)),
                       status=cls.CANCELLED, cancelled_at=now(), cancelled_by="timeout")

    def rider_json(self):
        """What the rider sees: the driver's contact appears once they accept."""
        data = self._base_json()
        driver = self.driver
        if driver is not None and self.status != self.CANCELLED:
            live = self.status in self.DRIVER_ACTIVE and driver.lat is not None
            data["driver"] = {
                "name": driver.user.name,
                "phone": driver.user.phone,
                "company": driver.company,
                "vehicle": {"make": driver.vehicle_make, "model": driver.vehicle_model,
                            "color": driver.vehicle_color, "plate": driver.plate_number},
                "rating": driver.rating_summary(),
                "location": {"lat": driver.lat, "lng": driver.lng} if live else None,
            }
            if live and self.status == self.ACCEPTED:
                data["driver_eta_s"] = city_eta(distance(driver.lat, driver.lng, self.pickup_lat, self.pickup_lng))
            data["unread_messages"] = self.unread_for(RideMessage.RIDER)
        return data

    def driver_json(self, driver):
        """What a driver sees: the rider's contact only after accepting."""
        data = self._base_json()
        if driver.lat is not None:
            data["distance_to_pickup_m"] = int(php_round(distance(driver.lat, driver.lng, self.pickup_lat, self.pickup_lng)))
        if self.driver_id == driver.id:
            data["rider"] = {"name": self.rider.name, "phone": self.rider.phone}
            data["unread_messages"] = self.unread_for(RideMessage.DRIVER)
        return data

    @property
    def chat_open(self):
        """Rider and driver can write from the moment a driver accepts until the trip ends."""
        return self.driver_id is not None and self.status in self.DRIVER_ACTIVE

    def unread_for(self, reader):
        """Messages the other side sent that [reader] hasn't opened yet."""
        return RideMessage.objects.filter(ride_id=self.id, read_at__isnull=True).exclude(sender=reader).count()

    def _payment_json(self):
        method = self.payment_method or "cash"
        status = "cash" if method == "cash" else (self.payment_status or "pending")
        return {
            "method": method,
            "status": status,
            "label": self.PAYMENT_LABELS.get(status, status),
            "link": "teryaqpay://pay/" + self.payment_reference if status == "pending" and self.payment_reference else None,
        }

    def _base_json(self):
        return {
            "id": self.id,
            "status": self.status,
            "pickup": {"lat": self.pickup_lat, "lng": self.pickup_lng, "label": self.pickup_label},
            "dropoff": {"lat": self.dropoff_lat, "lng": self.dropoff_lng, "label": self.dropoff_label},
            "distance_m": self.distance_m,
            "duration_s": self.duration_s,
            "fare": self.fare,
            "currency": settings.TAXI["fare"]["currency"],
            "payment": self._payment_json(),
            "rating": self.rating,
            "cancelled_by": self.cancelled_by,
            "created_at": iso(self.created_at),
        }


class RideMessage(models.Model):
    """In-app chat between a ride's rider and its driver (new in the Django version)."""
    RIDER, DRIVER = "rider", "driver"
    SENDER_LABELS = {RIDER: "الراكب", DRIVER: "السائق"}
    QUICK_REPLIES = ["أنا بالطريق", "وصلت", "عم استناك", "دقيقتين وبكون عندك", "تمام، شكراً"]

    id = models.BigAutoField(primary_key=True)
    # The foreign key (ON DELETE CASCADE) is made in SQL by migration 0002: Django 5.2 can't
    # declare a database-level cascade, and rides are deleted in SQL by the demo reset.
    ride = models.ForeignKey(Ride, models.DO_NOTHING, db_constraint=False, related_name="messages", verbose_name="الرحلة")
    sender = models.CharField("من", max_length=10, choices=list(SENDER_LABELS.items()))
    body = models.CharField("الرسالة", max_length=500)
    created_at = models.DateTimeField("أُرسلت")
    read_at = models.DateTimeField("قُرئت", null=True, blank=True)

    class Meta:
        db_table = "ride_messages"
        ordering = ["id"]
        verbose_name = "رسالة"
        verbose_name_plural = "المحادثة"

    def __str__(self):
        return self.body[:40]

    def json(self, reader):
        return {
            "id": self.id,
            "from": self.sender,
            "mine": self.sender == reader,
            "body": self.body,
            "sent_at": iso(self.created_at),
            "read": self.read_at is not None,
        }


# ----------------------------------------------------------- public transport
class TransitStop(Stamped):
    id = models.BigAutoField(primary_key=True)
    name = models.CharField("الاسم", max_length=120)
    city = models.CharField("المدينة", max_length=60)
    lat = LatLng("خط العرض")
    lng = LatLng("خط الطول")

    class Meta:
        managed = False
        db_table = "transit_stops"
        verbose_name = "موقف"
        verbose_name_plural = "المواقف"

    def __str__(self):
        return f"{self.name} ({self.city})"


class TransitLine(Stamped):
    MICROBUS, CITY_BUS, INTERCITY = "microbus", "city_bus", "intercity"
    TYPE_LABELS = {MICROBUS: "سرفيس", CITY_BUS: "باص داخلي", INTERCITY: "بين المحافظات"}

    id = models.BigAutoField(primary_key=True)
    name = models.CharField("اسم الخط", max_length=150)
    code = models.CharField("الرقم", max_length=20, null=True, blank=True)
    type = models.CharField("النوع", max_length=20, choices=list(TYPE_LABELS.items()))
    operator = models.CharField("المشغّل", max_length=100, null=True, blank=True)
    color = models.CharField("اللون", max_length=9, default="#0B7A6E")
    fare = models.IntegerField("الأجرة")
    is_active = models.BooleanField("فعّال", default=True)
    shape = Json("مسار الشوارع", null=True, blank=True)
    source = models.CharField("المصدر", max_length=100, null=True, blank=True)

    class Meta:
        managed = False
        db_table = "transit_lines"
        verbose_name = "خط نقل"
        verbose_name_plural = "خطوط النقل"

    def __str__(self):
        return self.name

    @property
    def stops(self):
        """Stops in travel order, each with .position and .minutes (the pivot)."""
        if not hasattr(self, "_stops"):
            load_stops([self])
        return self._stops

    @property
    def departures(self):
        if not hasattr(self, "_departures"):
            self._departures = list(TransitDeparture.objects.filter(line_id=self.id).order_by("departs_at"))
        return self._departures

    def is_verified(self):
        return self.source != "تقريبي"

    def summary(self):
        return {
            "id": self.id, "name": self.name, "code": self.code, "type": self.type,
            "type_label": self.TYPE_LABELS.get(self.type, self.type),
            "operator": self.operator, "color": self.color, "fare": self.fare,
        }

    def path_between(self, a, b):
        """The street path between two stops (inclusive), or straight lines without a shape."""
        stops = self.stops
        i = next((k for k, s in enumerate(stops) if s.id == a.id), None)
        j = next((k for k, s in enumerate(stops) if s.id == b.id), None)
        straight = [[s.lat, s.lng] for s in stops[i:j + 1]] if i is not None and j is not None and j >= i else []
        shape = self.shape
        if not shape or len(shape) < 2:
            return straight
        x = self._nearest(shape, a.lat, a.lng, 0)
        y = self._nearest(shape, b.lat, b.lng, x)
        if y <= x:
            return straight
        return [[a.lat, a.lng], *shape[x:y + 1], [b.lat, b.lng]]

    @staticmethod
    def _nearest(shape, lat, lng, start):
        import math
        best, best_d = start, math.inf
        cos = math.cos(math.radians(lat))
        for k in range(start, len(shape)):
            d = (shape[k][0] - lat) ** 2 + ((shape[k][1] - lng) * cos) ** 2
            if d < best_d:
                best_d, best = d, k
        return best


def load_stops(lines):
    """Laravel's with('stops') for many lines in one query."""
    lines = [line for line in lines if not hasattr(line, "_stops")]
    if not lines:
        return
    by_line = {line.id: [] for line in lines}
    rows = TransitLineStop.objects.filter(line_id__in=list(by_line)).select_related("stop").order_by("position")
    for row in rows:
        stop = row.stop
        stop.position = row.position
        stop.minutes = row.minutes_from_start
        by_line[row.line_id].append(stop)
    for line in lines:
        line._stops = by_line[line.id]


def load_departures(lines):
    by_line = {line.id: [] for line in lines}
    for d in TransitDeparture.objects.filter(line_id__in=list(by_line)).order_by("departs_at"):
        by_line[d.line_id].append(d)
    for line in lines:
        line._departures = by_line[line.id]


class TransitLineStop(Stamped):
    id = models.BigAutoField(primary_key=True)
    line = models.ForeignKey(TransitLine, models.DO_NOTHING, related_name="line_stops", verbose_name="الخط")
    stop = models.ForeignKey(TransitStop, models.DO_NOTHING, related_name="line_stops", verbose_name="الموقف")
    position = models.SmallIntegerField("الترتيب")
    minutes_from_start = models.SmallIntegerField("الدقائق من أول الخط")

    class Meta:
        managed = False
        db_table = "transit_line_stops"
        verbose_name = "موقف على الخط"
        verbose_name_plural = "المواقف بالترتيب"


class TransitDeparture(Stamped):
    DAY_LABELS = {0: "الأحد", 1: "الاثنين", 2: "الثلاثاء", 3: "الأربعاء", 4: "الخميس", 5: "الجمعة", 6: "السبت"}

    id = models.BigAutoField(primary_key=True)
    line = models.ForeignKey(TransitLine, models.DO_NOTHING, related_name="departure_rows", verbose_name="الخط")
    departs_at = models.TimeField("وقت الانطلاق")
    days = Json("الأيام", null=True, blank=True)
    price = models.IntegerField("السعر", null=True, blank=True)
    seats = models.SmallIntegerField("المقاعد", null=True, blank=True)

    class Meta:
        managed = False
        db_table = "transit_departures"
        verbose_name = "رحلة مجدولة"
        verbose_name_plural = "مواعيد الانطلاق"

    def runs_on(self, day_of_week):
        """0 = Sunday, like Carbon's dayOfWeek."""
        return not self.days or day_of_week in [int(d) for d in self.days]


def day_of_week(dt):
    return (dt.weekday() + 1) % 7


class LiveQuerySet(models.QuerySet):
    def live(self):
        return self.filter(is_active=True, lat__isnull=False,
                           location_updated_at__gt=now() - timedelta(seconds=TransitVehicle.LIVE_SECONDS))


class TransitVehicle(Stamped):
    LIVE_SECONDS = 180
    _ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

    id = models.BigAutoField(primary_key=True)
    line = models.ForeignKey(TransitLine, models.DO_NOTHING, null=True, blank=True, related_name="vehicles", verbose_name="الخط")
    plate_number = models.CharField("رقم اللوحة", max_length=30, unique=True)
    type = models.CharField("النوع", max_length=20, choices=list(TransitLine.TYPE_LABELS.items()))
    capacity = models.SmallIntegerField("السعة", default=14)
    tracker_token_hash = models.CharField(max_length=64, null=True, blank=True, unique=True)
    lat = LatLng(null=True, blank=True)
    lng = LatLng(null=True, blank=True)
    speed_kmh = models.FloatField("السرعة", null=True, blank=True)
    location_updated_at = models.DateTimeField("آخر موقع", null=True, blank=True)
    is_active = models.BooleanField("فعّالة", default=True)

    objects = LiveQuerySet.as_manager()

    class Meta:
        managed = False
        db_table = "transit_vehicles"
        verbose_name = "مركبة"
        verbose_name_plural = "المركبات"

    def __str__(self):
        return self.plate_number

    def is_live(self):
        return bool(self.is_active and self.lat is not None and self.location_updated_at is not None
                    and self.location_updated_at > now() - timedelta(seconds=self.LIVE_SECONDS))

    def issue_tracker_code(self):
        """A new code for the tracking phone; only its hash is kept, so it is shown once."""
        code = "".join(secrets.choice(self._ALPHABET) for _ in range(8))
        self.change(tracker_token_hash=self.hash_code(code))
        return code[:4] + "-" + code[4:]

    @staticmethod
    def hash_code(code):
        return crypto.sha256(re.sub(r"[^A-Za-z0-9]", "", code).upper())

    @classmethod
    def find_by_tracker_code(cls, code):
        if not code:
            return None
        return cls.objects.filter(tracker_token_hash=cls.hash_code(code)).first()
