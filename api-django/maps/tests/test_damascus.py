"""The real Damascus network file (maps/data/damascus_transit.json)."""
import json
from pathlib import Path

from maps import network
from maps.models import TransitLine, TransitStop, TransitVehicle, load_stops
from maps.shared.geo import distance

from .base import ApiTest

FILE = Path(__file__).resolve().parents[1] / "data" / "damascus_transit.json"


class DamascusNetworkTest(ApiTest):
    def setUp(self):
        super().setUp()
        self.at("2026-11-15 09:00:00")

    def plan(self, a, b, c, d):
        return self.get_json(f"/api/transit/plan?from_lat={a}&from_lng={b}&to_lat={c}&to_lng={d}").json()["options"]

    def test_import_loads_lines_stops_and_street_shapes(self):
        result = network.import_file(FILE)
        data = json.loads(FILE.read_text(encoding="utf-8"))
        self.assertEqual(result["lines"], len(data["lines"]))
        self.assertEqual(TransitLine.objects.count(), result["lines"])
        self.assertGreater(TransitStop.objects.count(), 50)
        lines = list(TransitLine.objects.all())
        load_stops(lines)
        for line in lines:
            self.assertGreaterEqual(len(line.stops), 2, line.name)
            self.assertGreater(len(line.shape), len(line.stops), line.name)
            minutes = [s.minutes for s in line.stops]
            self.assertEqual(sorted(minutes), minutes, line.name)
        self.assertTrue(TransitLine.objects.get(name="سومرية – ثورة").is_verified())
        self.assertFalse(TransitLine.objects.get(name="برزة – جسر الرئيس").is_verified())

    def test_reimport_replaces_instead_of_duplicating_and_keeps_hand_made_lines(self):
        network.seed()
        manual = TransitLine.objects.create(name="خط يدوي", type="microbus", fare=10)
        intercity = TransitLine.objects.filter(type="intercity").count()
        network.import_file(FILE)
        network.import_file(FILE)
        self.assertEqual(network.import_file(FILE)["lines"], TransitLine.objects.filter(source__isnull=False).count())
        self.assertTrue(TransitLine.objects.filter(pk=manual.pk).exists())
        self.assertEqual(TransitLine.objects.filter(type="intercity").count(), intercity)
        self.assertEqual(TransitLine.objects.filter(operator__endswith=network.TAG).exclude(type="intercity").count(), 0)

    def test_rides_follow_the_streets(self):
        network.import_file(FILE)
        best = self.plan(33.5519, 36.3260, 33.4985, 36.2805)[0]
        for ride in (leg for leg in best["legs"] if leg["type"] == "ride"):
            self.assertGreater(len(ride["path"]), ride["stops"] + 1)

    def test_two_changes_when_needed(self):
        network.import_file(FILE)
        best = self.plan(33.5265, 36.2785, 33.4745, 36.2893)[0]
        self.assertEqual(best["transfers"], 2)
        self.assertEqual([leg for leg in best["legs"] if leg["type"] == "ride"][-1]["alight"]["name"], "القدم")

    def test_most_neighbourhood_pairs_have_an_option(self):
        network.import_file(FILE)
        places = {"المزة 86": (33.5056, 36.2437), "ركن الدين": (33.5400, 36.2988), "باب توما": (33.5137, 36.3152),
                  "الميدان": (33.4933, 36.2969), "برزة": (33.5519, 36.3260), "جرمانا": (33.4864, 36.3483),
                  "قدسيا": (33.5475, 36.2157), "كفرسوسة": (33.4985, 36.2805)}
        missing = [f"{a} → {b}" for a, f in places.items() for b, t in places.items()
                   if a != b and not self.plan(f[0], f[1], t[0], t[1])]
        self.assertEqual(missing, [])

    def test_demo_vehicles_move_along_the_street_shape(self):
        network.import_file(FILE, 1)
        network.tick(3)
        v = TransitVehicle.objects.filter(line__name="سومرية – ثورة").first()
        nearest = min(distance(p[0], p[1], v.lat, v.lng) for p in v.line.shape)
        self.assertLess(nearest, 60)
