"""Helpers in the spirit of Laravel's TestCase: JSON calls, Sanctum::actingAs, time travel, fakes."""
import itertools
import json
from unittest import mock

from django.core.cache import cache
from django.test import TestCase

from maps.accounts import issue_token
from maps.models import Driver, User
from maps.shared import clock
from maps.shared.clock import now

_n = itertools.count(1)


class FakeResponse:
    def __init__(self, data, status=200):
        self._data = data
        self.status_code = status
        self.ok = 200 <= status < 300
        self.text = json.dumps(data) if data is not None else ""

    def json(self):
        if self._data is None:
            raise ValueError("no json")
        return self._data


def make_user(**fields):
    n = next(_n)
    password = fields.pop("password", "password")
    user = User(name=fields.pop("name", f"مستخدم {n}"), phone=fields.pop("phone", "+96393%07d" % n), **fields)
    user.set_password(password)
    user.save()
    return user


def online_driver(plate="دمشق 123456", lat=33.515, lng=36.31):
    driver = Driver.objects.create(user_id=make_user().id, vehicle_make="كيا", vehicle_model="ريو",
                                   vehicle_color="أصفر", plate_number=plate)
    driver.change(status=Driver.APPROVED, approved_at=now(), is_online=True, lat=lat, lng=lng, location_updated_at=now())
    return driver


class ApiTest(TestCase):
    def setUp(self):
        cache.clear()
        clock.travel_back()
        self.token = None
        self.osrm = mock.patch("maps.taxi.requests.get", side_effect=self.routing)
        self.osrm.start()
        self.addCleanup(self.osrm.stop)
        self.addCleanup(clock.travel_back)

    routing_up = True

    def routing(self, *args, **kwargs):
        if self.routing_up:
            return FakeResponse({"routes": [{"distance": 3000, "duration": 600}]})
        return FakeResponse(None, 503)

    def acting_as(self, user):
        self.token = issue_token(user, "test")
        return user

    def _headers(self, extra):
        h = {"HTTP_ACCEPT": "application/json"}
        if self.token:
            h["HTTP_AUTHORIZATION"] = "Bearer " + self.token
        for k, v in (extra or {}).items():
            h["HTTP_" + k.upper().replace("-", "_")] = v
        return h

    def get_json(self, url, headers=None):
        return self.client.get(url, **self._headers(headers))

    def post_json(self, url, data=None, headers=None):
        return self.client.post(url, json.dumps(data or {}), content_type="application/json", **self._headers(headers))

    def travel(self, **delta):
        from datetime import timedelta
        clock.travel(to=now() + timedelta(**delta))

    def at(self, text):
        from datetime import datetime
        clock.travel(to=datetime.fromisoformat(text))

    def path(self, response, path):
        data = response.json()
        for seg in path.split("."):
            data = data[int(seg)] if isinstance(data, list) else data[seg]
        return data
