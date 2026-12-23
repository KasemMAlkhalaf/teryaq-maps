"""Demo accounts, drivers and rides for the panel (was database/demo/seed.php).
Every account uses a +9639999xxxxx phone; clear() removes them all."""
from datetime import timedelta

from .models import Driver, PersonalAccessToken, Ride, User
from .shared.clock import now

PHONE_PREFIX = "+9639999"


def clear():
    demo = User.objects.filter(phone__startswith=PHONE_PREFIX)
    ids = list(demo.values_list("id", flat=True))
    Ride.objects.filter(rider_id__in=ids).delete()
    PersonalAccessToken.objects.filter(tokenable_type=PersonalAccessToken.USER_TYPE, tokenable_id__in=ids).delete()
    removed = len(ids)
    demo.delete()
    return removed


def _user(name, phone, password):
    u = User(name=name, phone=phone)
    u.set_password(password)
    u.save()
    return u


def seed():
    admin = _user("مدير تجربة", "+963999900000", "admin1234")
    admin.change(is_admin=True)

    names = ["أبو سامر", "محمد الحلبي", "خالد", "رامي", "يوسف", "سلمى", "لينا", "أحمد", "نور", "هبة"]
    users = [_user(n, "+9639999%05d" % (i + 1), "secret123") for i, n in enumerate(names)]

    cars = [("كيا", "ريو", "أصفر"), ("هيونداي", "أفانتي", "أبيض"), ("شيري", "QQ", "أصفر"), ("سابا", "141", "أبيض"), ("كيا", "سيراتو", "أسود")]
    spots = [(33.5150, 36.3000), (33.5100, 36.2850), (33.5230, 36.2950), (33.5000, 36.3100), (33.5300, 36.3200)]
    drivers = []
    t = now()
    for i, u in enumerate(users[:5]):
        d = Driver.objects.create(user_id=u.id, vehicle_make=cars[i][0], vehicle_model=cars[i][1], vehicle_color=cars[i][2],
                                  plate_number=f"دمشق {400100 + i * 37}", company="تكسي الشام" if i == 1 else None)
        d.change(status=Driver.APPROVED if i < 4 else Driver.PENDING, approved_at=t - timedelta(days=10) if i < 4 else None,
                 is_online=i < 3, lat=spots[i][0], lng=spots[i][1], location_updated_at=t)
        drivers.append(d)

    places = [
        ("الجامع الأموي", 33.5114, 36.3066), ("قلعة دمشق", 33.5117, 36.3018), ("ساحة الأمويين", 33.5132, 36.2771),
        ("باب توما", 33.5133, 36.3155), ("جامعة دمشق", 33.5110, 36.2900), ("المزة", 33.5000, 36.2450),
        ("ساحة المرجة", 33.5115, 36.2985), ("مشفى المواساة", 33.5050, 36.2700),
    ]
    riders = users[5:]
    comments = ["سائق محترم", "سيارة نضيفة", None, "تأخر شوي", None, "ممتاز"]
    for day in range(13, -1, -1):
        for k in range(2 + (day * 7) % 5):
            a, b = places[(day + k) % 8], places[(day + k + 3) % 8]
            cancelled = (day + k) % 6 == 0
            at = (t - timedelta(days=day)).replace(hour=8 + (k * 3) % 13, minute=(k * 17) % 60, second=0)
            rating = None if cancelled else [5, 4, 5, 3, 5, 2, 4][(day + k) % 7]
            r = Ride.objects.create(
                rider_id=riders[(day + k) % 5].id,
                driver_id=None if cancelled else drivers[(day + k) % 4].id,
                status=Ride.CANCELLED if cancelled else Ride.COMPLETED,
                pickup_lat=a[1], pickup_lng=a[2], pickup_label=a[0],
                dropoff_lat=b[1], dropoff_lng=b[2], dropoff_label=b[0],
                distance_m=1500 + (k * 900) % 6000, duration_s=300 + (k * 200) % 1200, fare=100 + (k * 35) % 200,
                accepted_at=None if cancelled else at + timedelta(minutes=2),
                completed_at=None if cancelled else at + timedelta(minutes=20),
                cancelled_at=at + timedelta(minutes=10) if cancelled else None,
                cancelled_by="timeout" if cancelled else None,
                rating=rating, rating_comment=comments[(day + k) % 6] if rating else None,
            )
            Ride.objects.filter(pk=r.pk).update(created_at=at, updated_at=at)

    # Live: one ride on the way, one request waiting.
    Ride.objects.create(rider_id=riders[0].id, driver_id=drivers[0].id, status=Ride.ACCEPTED,
                        pickup_lat=33.5133, pickup_lng=36.3155, pickup_label="باب توما",
                        dropoff_lat=33.5132, dropoff_lng=36.2771, dropoff_label="ساحة الأمويين",
                        distance_m=4100, duration_s=600, fare=155, accepted_at=t)
    Ride.objects.create(rider_id=riders[1].id, status=Ride.REQUESTED,
                        pickup_lat=33.5050, pickup_lng=36.2700, pickup_label="مشفى المواساة",
                        dropoff_lat=33.5000, dropoff_lng=36.2450, dropoff_label="المزة",
                        distance_m=2600, duration_s=420, fare=120)
    users[9].suspend("رسائل مسيئة للسائقين")
    return f"seeded: {User.objects.count()} users, {Driver.objects.count()} drivers, {Ride.objects.count()} rides"
