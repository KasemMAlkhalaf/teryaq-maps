"""The staff panel (was AdminPanelTest for Filament)."""
from django.test import TestCase

from maps import demo, network
from maps.models import Driver, PersonalAccessToken, Ride, Setting, TransitLine, TransitVehicle, User
from maps.shared import clock

from .base import make_user


class StaffPanelTest(TestCase):
    def setUp(self):
        clock.travel_back()
        demo.seed()
        network.seed()
        self.admin = User.objects.get(phone="+963999900000")

    def login(self):
        r = self.client.post("/admin/login/?next=/admin/", {"username": "0999 900 000", "password": "admin1234"})
        self.assertEqual(r.status_code, 302, r.content[:500])

    def test_only_active_admins_get_in(self):
        self.assertEqual(self.client.get("/admin/").status_code, 302)
        make_user(phone="+963933000111", password="secret123")
        r = self.client.post("/admin/login/", {"username": "0933000111", "password": "secret123"})
        self.assertEqual(r.status_code, 200)  # form shown again: not an admin
        self.admin.suspend()
        r = self.client.post("/admin/login/", {"username": "0999900000", "password": "admin1234"})
        self.assertEqual(r.status_code, 200)

    def test_every_page_renders(self):
        self.login()
        ride = Ride.objects.first()
        pages = ["/admin/", "/admin/live-map/", "/admin/taxi-settings/",
                 "/admin/maps/user/", f"/admin/maps/user/{self.admin.id}/change/", "/admin/maps/user/add/",
                 "/admin/maps/driver/", f"/admin/maps/driver/{Driver.objects.first().id}/change/",
                 "/admin/maps/ride/", f"/admin/maps/ride/{ride.id}/change/", "/admin/maps/ride/?show=active",
                 "/admin/maps/transitline/", f"/admin/maps/transitline/{TransitLine.objects.first().id}/change/",
                 "/admin/maps/transitline/add/", "/admin/maps/transitstop/", "/admin/maps/transitvehicle/",
                 f"/admin/maps/transitvehicle/{TransitVehicle.objects.first().id}/change/", "/admin/maps/user/?q=0999"]
        for url in pages:
            self.assertEqual(self.client.get(url).status_code, 200, url)
        self.assertContains(self.client.get("/admin/"), "رحلات اليوم")

    def test_live_map_data(self):
        self.login()
        data = self.client.get("/admin/live-map/data/").json()
        self.assertEqual(len(data["drivers"]), 3)
        self.assertEqual(len(data["requests"]), 1)
        self.assertEqual(len(data["buses"]), TransitVehicle.objects.count())

    def test_taxi_settings_change_the_fare(self):
        self.login()
        r = self.client.post("/admin/taxi-settings/", {"base": 100, "per_km": 20, "per_minute": 3, "minimum": 150,
                                                       "round_to": 10, "dispatch_radius_km": "3.5", "request_ttl_minutes": 5})
        self.assertEqual(r.status_code, 302)
        self.assertEqual(Setting.fare()["base"], 100)
        self.assertEqual(Setting.taxi("dispatch_radius_m"), 3500)
        self.assertEqual(Setting.taxi("request_ttl_minutes"), 5)

    def test_suspend_and_unsuspend_a_user(self):
        self.login()
        user = make_user()
        from maps.accounts import issue_token
        issue_token(user, "phone")
        self.client.post(f"/admin/maps/user/{user.id}/suspend/", {"reason": "إزعاج"})
        user.refresh_from_db()
        self.assertEqual(user.suspension_reason, "إزعاج")
        self.assertFalse(PersonalAccessToken.objects.filter(tokenable_id=user.id).exists())
        self.client.post(f"/admin/maps/user/{user.id}/unsuspend/")
        user.refresh_from_db()
        self.assertIsNone(user.suspended_at)
        self.client.post(f"/admin/maps/user/{self.admin.id}/suspend/")
        self.admin.refresh_from_db()
        self.assertIsNone(self.admin.suspended_at, "an admin can't suspend themselves")

    def test_create_and_edit_a_user(self):
        self.login()
        r = self.client.post("/admin/maps/user/add/", {"name": "موظف", "phone": "0944 123 456", "new_password": "secret123",
                                                       "is_admin": "on", "_save": "1"})
        self.assertEqual(r.status_code, 302, r.content[:2000])
        user = User.objects.get(phone="+963944123456")
        self.assertTrue(user.is_admin and user.check_password("secret123"))
        r = self.client.post("/admin/maps/user/add/", {"name": "تاني", "phone": "00963944123456", "new_password": "secret123"})
        self.assertContains(r, "يوجد حساب مسجّل بهذا الرقم.")

    def test_approve_and_suspend_drivers(self):
        self.login()
        pending = Driver.objects.get(status=Driver.PENDING)
        self.client.post(f"/admin/maps/driver/{pending.id}/approve/")
        pending.refresh_from_db()
        self.assertEqual(pending.status, Driver.APPROVED)
        busy = Ride.objects.get(status=Ride.ACCEPTED).driver
        self.client.post(f"/admin/maps/driver/{busy.id}/suspend/")
        self.assertEqual(Ride.objects.filter(status=Ride.REQUESTED).count(), 2, "its ride went back to the queue")

    def test_cancel_a_ride(self):
        self.login()
        ride = Ride.objects.get(status=Ride.REQUESTED)
        self.client.post(f"/admin/maps/ride/{ride.id}/cancel/")
        ride.refresh_from_db()
        self.assertEqual((ride.status, ride.cancelled_by), (Ride.CANCELLED, "admin"))

    def test_tracker_code_is_shown_once_and_works(self):
        self.login()
        v = TransitVehicle.objects.first()
        r = self.client.post(f"/admin/maps/transitvehicle/{v.id}/tracker/", follow=True)
        text = [str(m) for m in r.context["messages"]][0]
        code = text.split(": ")[1].split(" ")[0]
        self.assertEqual(TransitVehicle.find_by_tracker_code(code).id, v.id)
