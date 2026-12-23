import json
from unittest import mock

from django.core.management import call_command
from django.test import override_settings

from maps.models import Driver, Ride
from maps.shared import crypto
from maps.shared.clock import timestamp

from .base import ApiTest, FakeResponse, make_user, online_driver

# Umayyad Mosque -> Damascus Citadel, roughly.
TRIP = {
    "pickup": {"lat": 33.5114, "lng": 36.3066, "label": "الجامع الأموي"},
    "dropoff": {"lat": 33.5115, "lng": 36.3020, "label": "قلعة دمشق"},
}


class TaxiTest(ApiTest):
    def request_ride(self):
        self.acting_as(make_user())
        r = self.post_json("/api/taxi/rides", TRIP)
        self.assertEqual(r.status_code, 201)
        return Ride.objects.get(pk=r.json()["ride"]["id"])

    def test_quote_uses_road_distance_and_tariff(self):
        self.acting_as(make_user())
        # 50 base + 20 * 3 km + 3 * 10 min = 140
        q = self.post_json("/api/taxi/quote", TRIP).json()["quote"]
        self.assertEqual((q["distance_m"], q["duration_s"], q["fare"], q["currency"]), (3000, 600, 140, "ل.س"))

    def test_quote_falls_back_to_straight_line_when_routing_is_down(self):
        self.routing_up = False
        self.acting_as(make_user())
        q = self.post_json("/api/taxi/quote", TRIP).json()["quote"]
        self.assertGreater(q["distance_m"], 400)
        self.assertEqual(q["fare"], 100)  # the minimum fare

    def test_quote_rejects_points_outside_syria(self):
        self.acting_as(make_user())
        trip = json.loads(json.dumps(TRIP))
        trip["dropoff"]["lat"] = 30.0
        r = self.post_json("/api/taxi/quote", trip)
        self.assertEqual(r.status_code, 422)
        self.assertEqual(r.json()["errors"], {"dropoff.lat": ["الخدمة متاحة داخل سوريا فقط."]})

    def test_missing_points_use_the_wildcard_messages(self):
        self.acting_as(make_user())
        r = self.post_json("/api/taxi/rides", {"pickup": {"lat": 33.5}})
        errors = r.json()["errors"]
        self.assertEqual(errors["dropoff"], ["حدد نقطة الانطلاق والوجهة."])
        self.assertEqual(errors["pickup.lng"], ["حدد نقطة الانطلاق والوجهة."])
        self.assertEqual(errors["pickup.label"], ["حدد نقطة الانطلاق والوجهة."])

    def test_taxi_needs_an_account(self):
        self.assertEqual(self.post_json("/api/taxi/rides", TRIP).status_code, 401)

    def test_full_ride_from_request_to_rating(self):
        rider = make_user(name="سلمى")
        driver = online_driver()

        self.acting_as(rider)
        r = self.post_json("/api/taxi/rides", {**TRIP, "fare": 1})
        self.assertEqual(r.status_code, 201)
        ride = r.json()["ride"]
        self.assertEqual((ride["status"], ride["fare"]), ("requested", 140))
        self.assertNotIn("driver", ride)
        self.assertEqual(self.post_json("/api/taxi/rides", TRIP).status_code, 409)
        rid = ride["id"]

        self.acting_as(driver.user)
        rides = self.get_json("/api/driver/rides/available").json()["rides"]
        self.assertEqual([x["id"] for x in rides], [rid])
        self.assertNotIn("rider", rides[0])
        r = self.post_json(f"/api/driver/rides/{rid}/accept")
        self.assertEqual(self.path(r, "ride.status"), "accepted")
        self.assertEqual(self.path(r, "ride.rider.name"), "سلمى")

        self.acting_as(rider)
        r = self.get_json("/api/taxi/rides/current")
        self.assertEqual(self.path(r, "ride.status"), "accepted")
        self.assertEqual(self.path(r, "ride.driver.vehicle.plate"), "دمشق 123456")
        self.assertEqual(self.path(r, "ride.driver.location.lat"), 33.515)
        self.assertIn("driver_eta_s", r.json()["ride"])

        self.acting_as(driver.user)
        self.assertEqual(self.post_json(f"/api/driver/rides/{rid}/complete").status_code, 409)
        self.assertEqual(self.path(self.post_json(f"/api/driver/rides/{rid}/arrived"), "ride.status"), "arrived")
        self.assertEqual(self.path(self.post_json(f"/api/driver/rides/{rid}/start"), "ride.status"), "in_progress")
        self.assertEqual(self.path(self.post_json(f"/api/driver/rides/{rid}/complete"), "ride.status"), "completed")

        self.acting_as(rider)
        self.assertEqual(self.post_json(f"/api/taxi/rides/{rid}/cancel").status_code, 409)
        self.assertEqual(self.path(self.get_json("/api/taxi/rides/current"), "ride.status"), "completed")
        r = self.post_json(f"/api/taxi/rides/{rid}/rate", {"rating": 5, "comment": "سائق محترم"})
        self.assertEqual(self.path(r, "ride.rating"), 5)
        self.assertEqual(self.path(r, "ride.driver.rating.average"), 5)
        self.assertIn(b'"average":5,', r.content)  # PHP writes 5.0 as 5
        self.assertEqual(self.post_json(f"/api/taxi/rides/{rid}/rate", {"rating": 1}).status_code, 409)
        self.assertIsNone(self.get_json("/api/taxi/rides/current").json()["ride"])

    def test_only_one_driver_gets_a_ride(self):
        ride = self.request_ride()
        first, second = online_driver(), online_driver("حلب 987654")
        self.acting_as(first.user)
        self.assertEqual(self.post_json(f"/api/driver/rides/{ride.id}/accept").status_code, 200)
        self.acting_as(second.user)
        r = self.post_json(f"/api/driver/rides/{ride.id}/accept")
        self.assertEqual(r.status_code, 409)
        self.assertEqual(r.json()["message"], "الطلب أخدو سائق تاني أو انلغى.")
        self.assertEqual(self.get_json("/api/driver/rides/available").json()["rides"], [])

    def test_far_away_drivers_do_not_see_the_request(self):
        self.request_ride()
        self.acting_as(online_driver(lat=36.2021, lng=37.1343).user)
        self.assertEqual(self.get_json("/api/driver/rides/available").json()["rides"], [])

    def test_driver_can_release_a_ride_back_to_the_queue(self):
        ride = self.request_ride()
        self.acting_as(online_driver().user)
        self.assertEqual(self.post_json(f"/api/driver/rides/{ride.id}/accept").status_code, 200)
        r = self.post_json(f"/api/driver/rides/{ride.id}/release")
        self.assertEqual(r.content, b'{"ride":null}')
        ride.refresh_from_db()
        self.assertEqual((ride.status, ride.driver_id), ("requested", None))

    def test_unanswered_requests_expire(self):
        ride = self.request_ride()
        self.travel(minutes=11)
        self.acting_as(ride.rider)
        self.assertIsNone(self.get_json("/api/taxi/rides/current").json()["ride"])
        ride.refresh_from_db()
        self.assertEqual(ride.cancelled_by, "timeout")

    def test_riders_cannot_see_other_riders_rides(self):
        ride = self.request_ride()
        self.acting_as(make_user())
        self.assertEqual(self.get_json(f"/api/taxi/rides/{ride.id}").status_code, 404)
        self.assertEqual(self.post_json(f"/api/taxi/rides/{ride.id}/cancel").status_code, 404)

    def test_driver_application_needs_approval(self):
        self.acting_as(make_user(phone="+963944000111"))
        r = self.post_json("/api/driver", {"vehicle_make": "كيا", "vehicle_model": "ريو", "vehicle_color": "أصفر",
                                           "plate_number": "دمشق 555"})
        self.assertEqual(r.status_code, 201)
        self.assertEqual(self.path(r, "driver.status"), "pending")
        self.assertEqual(self.path(r, "driver.rating"), {"average": None, "count": 0})
        r = self.post_json("/api/driver/availability", {"online": True, "lat": 33.5, "lng": 36.3})
        self.assertEqual(r.status_code, 403)
        self.assertEqual(r.json()["message"], "حسابك كسائق لسا قيد المراجعة.")
        call_command("approve_driver", "0944 000 111", stdout=__import__("io").StringIO())
        r = self.post_json("/api/driver/availability", {"online": True, "lat": 33.5, "lng": 36.3})
        self.assertEqual(r.status_code, 200)
        self.assertIs(self.path(r, "driver.is_online"), True)

    def test_plate_numbers_are_unique(self):
        online_driver("دمشق 777")
        self.acting_as(make_user())
        r = self.post_json("/api/driver", {"vehicle_make": "هيونداي", "vehicle_model": "أفانتي", "vehicle_color": "أبيض",
                                           "plate_number": "دمشق 777"})
        self.assertEqual(r.status_code, 422)
        self.assertEqual(self.path(r, "errors.plate_number.0"), "هاللوحة مسجّلة لسائق تاني.")


SECRET = "whsec_taxi_test"


@override_settings(TERYAQ_BANK={"url": "https://bank.test", "api_key": "tbk_taxi.secret", "webhook_secret": SECRET,
                                "timeout": 8, "minor_per_fare_unit": 10000})
class TaxiPaymentTest(ApiTest):
    bank_status = 201

    def setUp(self):
        super().setUp()
        p = mock.patch("maps.taxi.requests.post", side_effect=self.bank)
        self.bank_post = p.start()
        self.addCleanup(p.stop)

    def bank(self, url, json=None, headers=None, timeout=None):
        if self.bank_status == 201:
            return FakeResponse({"data": {"id": "pi_ride_1", "status": "requires_payment"}}, 201)
        return FakeResponse({"error": {"code": "merchant_inactive"}}, self.bank_status)

    def finished_ride(self, method="teryaq_pay"):
        rider = make_user(name="سلمى")
        driver = online_driver(plate=f"دمشق {make_user().id}")
        self.acting_as(rider)
        r = self.post_json("/api/taxi/rides", {**TRIP, "payment_method": method})
        self.assertEqual(self.path(r, "ride.payment.method"), method)
        rid = r.json()["ride"]["id"]
        self.acting_as(driver.user)
        for step in ("accept", "arrived", "start"):
            self.assertEqual(self.post_json(f"/api/driver/rides/{rid}/{step}").status_code, 200)
        r = self.post_json(f"/api/driver/rides/{rid}/complete")
        self.assertEqual(self.path(r, "ride.status"), "completed")
        return rider, driver, rid

    def webhook(self, kind, data, secret=SECRET):
        body = json.dumps({"id": "evt_1", "type": kind, "data": data})
        t = int(timestamp())
        sig = f"t={t},v1=" + crypto.hmac_with(secret, f"{t}.{body}")
        return self.client.post("/api/payments/teryaq-bank/webhook", body, content_type="application/json",
                                HTTP_TERYAQ_SIGNATURE=sig)

    def test_the_quote_offers_wallet_payment_only_when_the_bank_is_connected(self):
        self.acting_as(make_user())
        self.assertEqual(self.path(self.post_json("/api/taxi/quote", TRIP), "quote.payment_methods"), ["cash", "teryaq_pay"])
        with override_settings(TERYAQ_BANK={"api_key": None, "webhook_secret": SECRET}):
            self.assertEqual(self.path(self.post_json("/api/taxi/quote", TRIP), "quote.payment_methods"), ["cash"])
            self.assertEqual(self.post_json("/api/taxi/rides", {**TRIP, "payment_method": "teryaq_pay"}).status_code, 422)

    def test_wallet_ride_is_requested_from_the_bank_and_the_signed_webhook_marks_it_paid(self):
        rider, _, rid = self.finished_ride()
        fare = Ride.objects.get(pk=rid).fare
        args, kwargs = self.bank_post.call_args
        self.assertTrue(args[0].endswith("/api/v1/merchant-api/payments"))
        self.assertEqual(kwargs["json"]["amount_minor"], fare * 10000)
        self.assertEqual(kwargs["json"]["reference"], f"RIDE-{rid}")
        self.assertEqual(kwargs["headers"]["Idempotency-Key"], f"teryaq-ride-{rid}")
        self.assertEqual(self.bank_post.call_count, 1)

        self.acting_as(rider)
        r = self.get_json(f"/api/taxi/rides/{rid}")
        self.assertEqual(self.path(r, "ride.payment.status"), "pending")
        self.assertEqual(self.path(r, "ride.payment.link"), "teryaqpay://pay/pi_ride_1")
        self.assertIn(b'"teryaqpay:\\/\\/pay\\/pi_ride_1"', r.content)

        self.assertEqual(self.webhook("payment.succeeded", {"id": "pi_ride_1", "amount_minor": fare * 10000}, "wrong").status_code, 400)
        self.assertEqual(self.webhook("payment.succeeded", {"id": "pi_ride_1", "amount_minor": 5}).status_code, 422)
        self.assertEqual(self.webhook("payment.succeeded", {"id": "pi_ride_1", "amount_minor": fare * 10000}).status_code, 200)
        self.assertEqual(self.webhook("payment.succeeded", {"id": "pi_ride_1", "amount_minor": fare * 10000}).status_code, 200)

        r = self.get_json(f"/api/taxi/rides/{rid}")
        self.assertEqual(self.path(r, "ride.payment.status"), "paid")
        self.assertEqual(self.path(r, "ride.payment.label"), "مدفوعة من ترياق بنك")
        self.assertIsNone(self.path(r, "ride.payment.link"))

    def test_if_the_bank_is_down_or_the_request_expires_the_rider_pays_cash(self):
        self.bank_status = 503
        _, _, rid = self.finished_ride()
        self.assertEqual(Ride.objects.get(pk=rid).payment_status, "failed")
        self.bank_status = 201
        _, _, rid2 = self.finished_ride()
        self.assertEqual(self.webhook("payment.expired", {"id": "pi_ride_1"}).status_code, 200)
        self.assertEqual(Ride.objects.get(pk=rid2).payment_status, "failed")

    def test_cash_rides_never_touch_the_bank(self):
        rider, _, rid = self.finished_ride("cash")
        self.bank_post.assert_not_called()
        self.acting_as(rider)
        r = self.get_json(f"/api/taxi/rides/{rid}")
        self.assertEqual(self.path(r, "ride.payment.status"), "cash")
        self.assertEqual(self.path(r, "ride.payment.label"), "نقداً للسائق")
