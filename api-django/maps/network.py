"""The demo transit network, its moving buses, and the Damascus network import
(was App.Support.TransitDemo and TransitImport)."""
import json
import math
import re

from django.db import transaction
from django.db.models import Q

from .models import LaravelCache, TransitDeparture, TransitLine, TransitLineStop, TransitStop, TransitVehicle, load_stops
from .shared.clock import now
from .shared.geo import distance

TAG = "(تجريبي)"
PLATE_PREFIX = "تجريبي"
CLOCK = "transit-demo-clock"

# Approximate stops and times, NOT real data. name => (city, lat, lng)
STOPS = {
    "المزة جبل": ("دمشق", 33.5072, 36.2395),
    "المزة أوتستراد": ("دمشق", 33.5035, 36.2550),
    "ساحة الأمويين": ("دمشق", 33.5132, 36.2771),
    "جسر الرئيس": ("دمشق", 33.5122, 36.2904),
    "البرامكة": ("دمشق", 33.5066, 36.2898),
    "المرجة": ("دمشق", 33.5115, 36.2985),
    "شارع الثورة": ("دمشق", 33.5180, 36.3005),
    "ساحة العباسيين": ("دمشق", 33.5255, 36.3195),
    "ركن الدين": ("دمشق", 33.5345, 36.2985),
    "جرمانا": ("دمشق", 33.4880, 36.3460),
    "الطبالة": ("دمشق", 33.4985, 36.3290),
    "باب مصلى": ("دمشق", 33.4990, 36.3045),
    "كراج البولمان": ("دمشق", 33.5410, 36.3330),
    "كراج حمص": ("حمص", 34.7468, 36.7137),
    "كراج حماة": ("حماة", 35.1350, 36.7480),
    "كراج حلب": ("حلب", 36.1700, 37.1350),
    "كراج طرطوس": ("طرطوس", 34.8890, 35.8866),
    "كراج اللاذقية": ("اللاذقية", 35.5240, 35.7880),
}

# (name, code, type, operator, color, fare, [(stop, minutes)], vehicles, [(time, price)], two-way)
LINES = [
    ("مزة جبل – كراجات", "12", TransitLine.MICROBUS, "سرافيس دمشق", "#E65100", 50,
     [("المزة جبل", 0), ("المزة أوتستراد", 6), ("ساحة الأمويين", 12), ("جسر الرئيس", 17),
      ("المرجة", 21), ("شارع الثورة", 25), ("ساحة العباسيين", 32), ("كراج البولمان", 40)], 3, [], True),
    ("جرمانا – البرامكة", "7", TransitLine.MICROBUS, "سرافيس دمشق", "#6A1B9A", 40,
     [("جرمانا", 0), ("الطبالة", 8), ("باب مصلى", 16), ("البرامكة", 24)], 3, [], True),
    ("ركن الدين – البرامكة", "B3", TransitLine.CITY_BUS, "ترياق للنقل", "#0B7A6E", 30,
     [("ركن الدين", 0), ("شارع الثورة", 8), ("المرجة", 13), ("جسر الرئيس", 17), ("البرامكة", 21)], 2, [], True),
    ("دمشق – حمص – حماة – حلب", None, TransitLine.INTERCITY, "ترياق للنقل", "#1565C0", 650,
     [("كراج البولمان", 0), ("كراج حمص", 120), ("كراج حماة", 170), ("كراج حلب", 330)], 1,
     [("06:00", 650), ("08:30", 650), ("11:00", 650), ("14:00", 650), ("17:30", 700), ("23:00", 700)], True),
    ("دمشق – حمص – طرطوس – اللاذقية", None, TransitLine.INTERCITY, "الساحل للسفر", "#00838F", 600,
     [("كراج البولمان", 0), ("كراج حمص", 120), ("كراج طرطوس", 210), ("كراج اللاذقية", 270)], 1,
     [("07:00", 600), ("10:00", 600), ("15:00", 600), ("22:00", 650)], True),
]


def _capacity(kind):
    return {TransitLine.MICROBUS: 14, TransitLine.CITY_BUS: 40}.get(kind, 33)


def _without_lines(qs):
    return qs.exclude(id__in=TransitLineStop.objects.values("stop_id"))


def seed():
    clear()
    with transaction.atomic():
        stops = {}
        for name, (city, lat, lng) in STOPS.items():
            stop = TransitStop.objects.filter(name=name, city=city).first()
            stops[name] = stop or TransitStop.objects.create(name=name, city=city, lat=lat, lng=lng)
        plate, count = 100, 0
        for name, code, kind, operator, color, fare, path, vehicles, departures, two_way in LINES:
            directions = [(name, path)]
            if two_way:
                end = path[-1][1]
                back = [(p[0], end - p[1]) for p in reversed(path)]
                directions.append((" – ".join(reversed(name.split(" – "))), back))
            for line_name, line_stops in directions:
                line = TransitLine.objects.create(name=line_name, code=code, type=kind, operator=f"{operator} {TAG}",
                                                  color=color, fare=fare)
                count += 1
                for i, (stop, minutes) in enumerate(line_stops):
                    TransitLineStop.objects.create(line_id=line.id, stop_id=stops[stop].id, position=i + 1,
                                                   minutes_from_start=minutes)
                for time, price in departures:
                    TransitDeparture.objects.create(line_id=line.id, departs_at=time, price=price, seats=33)
                for _ in range(vehicles):
                    TransitVehicle.objects.create(line_id=line.id, plate_number=f"{PLATE_PREFIX} {plate}", type=kind,
                                                  capacity=_capacity(kind))
                    plate += 1
        tick(0)
        demo = TransitVehicle.objects.filter(plate_number__startswith=PLATE_PREFIX).count()
        return f"{count} lines, {len(stops)} stops, {demo} vehicles"


def clear():
    with transaction.atomic():
        TransitVehicle.objects.filter(plate_number__startswith=PLATE_PREFIX).delete()
        TransitLine.objects.filter(operator__endswith=TAG).delete()
        _without_lines(TransitStop.objects.filter(name__in=list(STOPS))).delete()
    LaravelCache.forget(CLOCK)


def tick(minutes):
    """Moves every demo vehicle along its line by `minutes` of route time, as real trackers would."""
    clock = LaravelCache.get_float(CLOCK) + minutes
    LaravelCache.forever(CLOCK, clock)
    vehicles = list(TransitVehicle.objects.filter(plate_number__startswith=PLATE_PREFIX).select_related("line"))
    groups = {}
    for v in vehicles:
        groups.setdefault(v.line_id, []).append(v)
    load_stops([g[0].line for g in groups.values() if g[0].line is not None])
    t = now()
    for group in groups.values():
        line = group[0].line
        stops = line.stops if line is not None else []
        if len(stops) < 2:
            continue
        total = stops[-1].minutes
        for i, v in enumerate(group):
            # Spread vehicles evenly along the line, then loop.
            at = math.fmod(clock + i * total / len(group), total)
            lat, lng = _point_at(line, stops, at)
            v.change(lat=lat, lng=lng, speed_kmh=30, location_updated_at=t)
    return len(vehicles)


def _point_at(line, stops, minutes):
    for i in range(len(stops) - 1):
        a, b = stops[i], stops[i + 1]
        if minutes <= b.minutes:
            f = (minutes - a.minutes) / (b.minutes - a.minutes) if b.minutes > a.minutes else 0
            return _along(line.path_between(a, b), f)  # follow the streets between the two stops
    return stops[-1].lat, stops[-1].lng


def _along(path, f):
    lengths = [distance(path[k - 1][0], path[k - 1][1], path[k][0], path[k][1]) for k in range(1, len(path))]
    goal = f * sum(lengths)
    for k, d in enumerate(lengths):
        if goal <= d and d > 0:
            g = goal / d
            return path[k][0] + g * (path[k + 1][0] - path[k][0]), path[k][1] + g * (path[k + 1][1] - path[k][1])
        goal -= d
    return path[-1][0], path[-1][1]


# ------------------------------------------------------------------ import
def import_file(path, vehicles_per_line=0):
    """Loads a city network file (data/*.json). Re-running replaces what the last import made
    and the demo city lines; lines staff added by hand and intercity lines stay."""
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    with transaction.atomic():
        clear_import()
        stops = {}
        for s in data["stops"]:
            stop = TransitStop.objects.filter(name=s["name"], city=s["city"]).first()
            if stop is None:
                stop = TransitStop(name=s["name"], city=s["city"])
            stop.lat, stop.lng = s["lat"], s["lng"]
            stop.save()
            stops[s["name"]] = stop
        plate, made = 500, 0
        for item in data["lines"]:
            line = TransitLine.objects.create(name=item["name"], type=item["type"], operator=item["operator"],
                                              color=item["color"], fare=item["fare"], shape=item["shape"],
                                              source=item["source"])
            for i, s in enumerate(item["stops"]):
                TransitLineStop.objects.create(line_id=line.id, stop_id=stops[s["name"]].id, position=i + 1,
                                               minutes_from_start=s["minutes"])
            for _ in range(vehicles_per_line):
                TransitVehicle.objects.create(line_id=line.id, plate_number=f"{PLATE_PREFIX} {plate}", type=line.type,
                                              capacity=14 if line.type == TransitLine.MICROBUS else 40)
                plate += 1
                made += 1
        if made:
            tick(0)
        return {"lines": len(data["lines"]), "stops": len(stops), "vehicles": made,
                "approximate": sum(1 for item in data["lines"] if item.get("source") == "تقريبي")}


def clear_import():
    ids = list(TransitLine.objects.filter(Q(source__isnull=False) | Q(operator__endswith=TAG) & ~Q(type=TransitLine.INTERCITY))
               .values_list("id", flat=True))
    TransitVehicle.objects.filter(line_id__in=ids, plate_number__startswith=PLATE_PREFIX).delete()
    TransitLine.objects.filter(id__in=ids).delete()
    _without_lines(TransitStop.objects.all()).delete()  # stops nothing uses any more
