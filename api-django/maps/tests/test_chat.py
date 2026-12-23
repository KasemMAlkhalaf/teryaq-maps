"""The in-app chat between a ride's rider and its driver."""
from django.db import connection

from maps.models import Ride, RideMessage
from maps.shared.clock import now

from .base import ApiTest, make_user, online_driver

TRIP = {"pickup": {"lat": 33.5138, "lng": 36.2765, "label": "المزة"},
        "dropoff": {"lat": 33.5115, "lng": 36.3009, "label": "الشعلان"}}


class ChatTest(ApiTest):
    def setUp(self):
        super().setUp()
        self.rider = make_user(name="سلمى")
        self.driver = online_driver()
        self.acting_as(self.rider)
        self.ride_id = self.path(self.post_json("/api/taxi/rides", TRIP), "ride.id")
        self.url = f"/api/taxi/rides/{self.ride_id}/messages"

    def accept(self):
        self.acting_as(self.driver.user)
        self.assertEqual(self.post_json(f"/api/driver/rides/{self.ride_id}/accept").status_code, 200)

    def test_no_chat_before_a_driver_accepts(self):
        r = self.post_json(self.url, {"body": "وينك؟"})
        self.assertEqual(r.status_code, 409)
        self.assertIn("المحادثة متاحة", r.json()["message"])
        r = self.get_json(self.url)
        self.assertEqual(r.json()["messages"], [])
        self.assertFalse(r.json()["open"])

    def test_rider_and_driver_talk(self):
        self.accept()
        r = self.post_json(self.url, {"body": "  أنا بالطريق  "})
        self.assertEqual(r.status_code, 201)
        self.assertEqual(self.path(r, "message.body"), "أنا بالطريق")
        self.assertEqual(self.path(r, "message.from"), "driver")
        self.assertTrue(self.path(r, "message.mine"))

        # The rider sees an unread badge on the ride, then reads it.
        self.acting_as(self.rider)
        self.assertEqual(self.path(self.get_json("/api/taxi/rides/current"), "ride.unread_messages"), 1)
        r = self.get_json(self.url)
        self.assertTrue(r.json()["open"])
        self.assertEqual([(m["from"], m["mine"], m["body"]) for m in r.json()["messages"]],
                         [("driver", False, "أنا بالطريق")])
        self.assertIn("وصلت", r.json()["quick_replies"])
        self.assertEqual(self.path(self.get_json("/api/taxi/rides/current"), "ride.unread_messages"), 0)

        first = r.json()["messages"][0]["id"]
        self.post_json(self.url, {"body": "تمام، عم استناك عند الباب"})

        # The driver gets only what's new, and the badge on their side.
        self.acting_as(self.driver.user)
        self.assertEqual(self.path(self.get_json("/api/driver/rides/current"), "ride.unread_messages"), 1)
        r = self.get_json(f"{self.url}?after={first}")
        self.assertEqual([m["body"] for m in r.json()["messages"]], ["تمام، عم استناك عند الباب"])
        self.assertTrue(self.get_json(self.url).json()["messages"][0]["read"], "the rider opened it")

    def test_strangers_cant_read_or_write(self):
        self.accept()
        self.acting_as(make_user())
        self.assertEqual(self.get_json(self.url).status_code, 404)
        self.assertEqual(self.post_json(self.url, {"body": "مرحبا"}).status_code, 404)
        self.acting_as(online_driver(plate="حلب 1").user)
        self.assertEqual(self.get_json(self.url).status_code, 404)

    def test_message_rules(self):
        self.accept()
        r = self.post_json(self.url, {"body": "   "})
        self.assertEqual(r.status_code, 422)
        self.assertEqual(r.json()["errors"]["body"], ["اكتب رسالة."])
        r = self.post_json(self.url, {"body": "ا" * 501})
        self.assertEqual(r.json()["errors"]["body"], ["الرسالة طويلة كتير (500 حرف كحد أقصى)."])

    def test_chat_closes_when_the_trip_ends_but_stays_readable(self):
        self.accept()
        self.post_json(self.url, {"body": "وصلت"})
        for step in ("arrived", "start", "complete"):
            self.post_json(f"/api/driver/rides/{self.ride_id}/{step}")
        self.assertEqual(self.post_json(self.url, {"body": "شكراً"}).status_code, 409)
        self.acting_as(self.rider)
        r = self.get_json(self.url)
        self.assertFalse(r.json()["open"])
        self.assertEqual(len(r.json()["messages"]), 1)

    def test_messages_go_with_their_ride(self):
        self.accept()
        self.post_json(self.url, {"body": "وصلت"})
        with connection.cursor() as c:
            c.execute("DELETE FROM rides WHERE id = %s", [self.ride_id])
        self.assertFalse(RideMessage.objects.exists())

    def test_staff_see_the_chat_on_the_ride_page(self):
        ride = Ride.objects.get(id=self.ride_id)
        RideMessage.objects.create(ride=ride, sender="rider", body="رسالة للإدارة", created_at=now())
        admin = make_user(is_admin=True, password="secret123")
        self.client.post("/admin/login/", {"username": admin.phone, "password": "secret123"})
        self.assertContains(self.client.get(f"/admin/maps/ride/{ride.id}/change/"), "رسالة للإدارة")
