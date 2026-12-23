from datetime import timedelta

from maps import network
from maps.models import TransitLine, TransitLineStop, TransitStop, TransitVehicle
from maps.shared.clock import now
from maps.transit import minutes_to, progress

from .base import ApiTest


class TransitTest(ApiTest):
    def setUp(self):
        super().setUp()
        # A straight east-west line: A (0 min) -> B (10 min) -> C (20 min).
        self.stops = {k: TransitStop.objects.create(name=k, city="دمشق", lat=33.50, lng=lng)
                      for k, lng in (("A", 36.27), ("B", 36.29), ("C", 36.31))}
        self.line = TransitLine.objects.create(name="A – C", type=TransitLine.MICROBUS, fare=50, color="#E65100")
        for i, (k, minutes) in enumerate((("A", 0), ("B", 10), ("C", 20))):
            TransitLineStop.objects.create(line_id=self.line.id, stop_id=self.stops[k].id, position=i + 1,
                                           minutes_from_start=minutes)

    def vehicle(self, plate, lng, stale=False):
        v = TransitVehicle.objects.create(line_id=self.line.id, plate_number=plate, type=TransitLine.MICROBUS)
        v.change(lat=33.50, lng=lng, location_updated_at=now() - timedelta(minutes=10) if stale else now())
        return v

    def test_progress_interpolates_between_stops(self):
        route = [{"lat": 33.50, "lng": 36.27, "minutes": 0}, {"lat": 33.50, "lng": 36.29, "minutes": 10},
                 {"lat": 33.50, "lng": 36.31, "minutes": 20}]
        self.assertAlmostEqual(progress(route, 33.5005, 36.28), 5, delta=0.01)
        self.assertEqual(minutes_to(5, 20), 15)
        self.assertIsNone(minutes_to(15, 10), "already passed B")
        self.assertIsNone(progress(route, 33.60, 36.28), "far off route")

    def test_stop_shows_live_arrivals_in_order(self):
        self.vehicle("near", 36.285)
        self.vehicle("far", 36.272)
        self.vehicle("passed", 36.30)
        self.vehicle("stale", 36.28, stale=True)
        r = self.get_json(f"/api/transit/stops/{self.stops['B'].id}")
        self.assertEqual(self.path(r, "stop.lines.0.type_label"), "سرفيس")
        arrivals = r.json()["arrivals"]
        self.assertEqual([a["plate"] for a in arrivals], ["near", "far"])
        self.assertEqual(arrivals[0]["eta_min"], 3)

    def test_nobody_boards_at_the_last_stop(self):
        self.vehicle("bus", 36.285)
        self.assertEqual(self.get_json(f"/api/transit/stops/{self.stops['C'].id}").json()["arrivals"], [])

    def test_nearby_stops_are_sorted_by_distance(self):
        stops = self.get_json("/api/transit/stops/nearby?lat=33.5&lng=36.288&radius=1500").json()["stops"]
        self.assertEqual([s["name"] for s in stops], ["B"])

    def test_nearby_validation_messages(self):
        r = self.get_json("/api/transit/stops/nearby?lat=abc&radius=5.5")
        self.assertEqual(r.json()["errors"], {
            "lat": ["The lat field must be a number.", "الخدمة متاحة داخل سوريا فقط."],
            "lng": ["حدد نقطة الانطلاق والوجهة."],
            "radius": ["The radius field must be an integer.", "The radius field must be between 100 and 5000."],
        })
        self.assertEqual(r.json()["message"], "The lat field must be a number. (and 4 more errors)")

    def test_line_returns_route_and_vehicles(self):
        self.vehicle("bus", 36.28)
        line = self.get_json(f"/api/transit/lines/{self.line.id}").json()["line"]
        self.assertEqual(len(line["stops"]), 3)
        self.assertEqual(line["stops"][2]["minutes"], 20)
        self.assertEqual(line["vehicles"][0]["plate"], "bus")
        self.assertEqual(line["vehicles"][0]["progress_min"], 5)

    def test_lines_list(self):
        self.vehicle("bus", 36.28)
        lines = self.get_json("/api/transit/lines").json()["lines"]
        self.assertEqual(lines[0]["from"], "A")
        self.assertEqual((lines[0]["to"], lines[0]["minutes"], lines[0]["live_vehicles"]), ("C", 20, 1))

    def test_intercity_trips_between_cities(self):
        self.at("2026-11-14 09:00:00")
        network.seed()
        trips = self.get_json("/api/transit/trips?from=حمص&to=حلب&date=2026-11-14").json()["trips"]
        # Damascus departures at 06:00 and 08:30 reach Homs at 08:00/10:30; the 08:00 one has left.
        self.assertEqual(trips[0]["departs_at"], "2026-11-14T10:30:00+03:00")
        self.assertEqual(trips[0]["arrives_at"], "2026-11-14T14:00:00+03:00")
        self.assertEqual(trips[0]["duration_min"], 210)
        self.assertEqual(trips[0]["from_stop"], "كراج حمص")
        self.assertEqual(self.get_json("/api/transit/trips?from=حلب&to=حلب").status_code, 422)
        r = self.get_json("/api/transit/trips?from=دمشق&to=حلب&date=2026-11-01")
        self.assertEqual(r.json()["errors"], {"date": ["اختر تاريخ اليوم أو بعده."]})
        self.assertIn("حلب", self.get_json("/api/transit/cities").json()["cities"])

    def test_tracker_reports_location_with_its_code(self):
        v = TransitVehicle.objects.create(line_id=self.line.id, plate_number="دمشق 1", type=TransitLine.MICROBUS)
        code = v.issue_tracker_code()
        self.assertEqual(self.get_json("/api/transit/tracker", {"X-Vehicle-Code": "wrong"}).status_code, 403)
        r = self.get_json("/api/transit/tracker", {"X-Vehicle-Code": code.replace("-", " ").lower()})
        self.assertEqual(self.path(r, "vehicle.line.name"), "A – C")
        r = self.post_json("/api/transit/tracker/location", {"lat": 33.50, "lng": 36.28, "speed_kmh": 30},
                           {"X-Vehicle-Code": code})
        self.assertEqual(r.content, b'{"ok":true}')
        self.assertEqual(r["X-RateLimit-Limit"], "30")
        v.refresh_from_db()
        self.assertTrue(v.is_live())
        v.issue_tracker_code()  # a new code disables the old phone
        self.assertEqual(self.get_json("/api/transit/tracker", {"X-Vehicle-Code": code}).status_code, 403)

    def test_demo_simulator_keeps_vehicles_live_and_clear_removes_it(self):
        network.seed()
        self.assertEqual(TransitVehicle.objects.count(), TransitVehicle.objects.live().count())
        self.travel(minutes=5)
        self.assertEqual(TransitVehicle.objects.live().count(), 0)
        network.tick(1)
        self.assertEqual(TransitVehicle.objects.count(), TransitVehicle.objects.live().count())
        network.clear()
        self.assertEqual(TransitVehicle.objects.count(), 0)
        self.assertEqual(TransitLine.objects.count(), 1, "only the test line is left")
        self.assertEqual(TransitStop.objects.count(), 3)


class TransitPlanTest(ApiTest):
    """Trip planning on the demo network."""

    def setUp(self):
        super().setUp()
        self.at("2026-11-14 09:00:00")
        network.seed()
        # No live vehicles: waits fall back to typical headways, so results are stable.
        TransitVehicle.objects.update(location_updated_at=None)

    def plan(self, a, b, c, d):
        r = self.get_json(f"/api/transit/plan?from_lat={a}&from_lng={b}&to_lat={c}&to_lng={d}")
        self.assertEqual(r.status_code, 200)
        return r.json()["options"]

    def rides(self, option):
        return [leg for leg in option["legs"] if leg["type"] == "ride"]

    def test_direct_line_with_walks_at_both_ends(self):
        best = self.plan(33.5075, 36.2420, 33.5120, 36.2975)[0]
        self.assertEqual([leg["type"] for leg in best["legs"]], ["walk", "ride", "walk"])
        ride = best["legs"][1]
        self.assertEqual(ride["line"]["name"], "مزة جبل – كراجات")
        self.assertEqual((ride["board"]["name"], ride["alight"]["name"]), ("المزة جبل", "المرجة"))
        self.assertEqual((ride["minutes"], ride["wait_min"]), (21, 6))
        self.assertEqual((best["fare"], best["transfers"]), (50, 0))
        self.assertEqual(len(ride["path"]), 5)

    def test_one_change_between_lines(self):
        options = self.plan(33.4885, 36.3450, 33.5125, 36.2910)
        transfer = next(o for o in options if o["transfers"] == 1)
        self.assertEqual([r["line"]["name"] for r in self.rides(transfer)], ["جرمانا – البرامكة", "البرامكة – ركن الدين"])
        self.assertEqual(transfer["fare"], 70)

    def test_never_changes_onto_the_same_line_going_back(self):
        for option in self.plan(33.5132, 36.2771, 33.5115, 36.2985):
            codes = [r["line"]["code"] for r in self.rides(option)]
            self.assertEqual(len(set(codes)), len(codes))

    def test_live_vehicle_sets_the_wait(self):
        v = TransitVehicle.objects.filter(line__name="مزة جبل – كراجات").order_by("id").first()
        v.change(lat=33.5132, lng=36.2771, location_updated_at=now())
        ride = self.plan(33.5123, 36.2905, 33.5180, 36.3005)[0]["legs"][1]
        self.assertEqual(ride["next_plate"], v.plate_number)
        self.assertEqual(ride["wait_min"], 4)

    def test_intercity_trip_uses_a_taxi_to_the_garage_and_the_timetable(self):
        best = self.plan(33.5132, 36.2771, 36.1700, 37.1350)[0]
        self.assertEqual(best["legs"][0]["type"], "taxi")
        self.assertEqual(best["legs"][1]["board"]["name"], "كراج البولمان")
        self.assertEqual(best["legs"][1]["departs_at"], "2026-11-14T11:00:00+03:00")

    def test_no_bus_for_a_short_walk(self):
        self.assertEqual(self.plan(33.5132, 36.2771, 33.5135, 36.2775), [])

    def test_no_options_where_there_are_no_lines(self):
        self.assertEqual(self.plan(35.3359, 40.1408, 35.3400, 40.1500), [])
