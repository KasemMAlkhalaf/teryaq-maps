"""Teryaq Transport: stops, lines, live vehicles, intercity trips, trip planning, trackers."""
import math
from datetime import datetime, timedelta

from django.db import connection
from django.db.models import Count

from .models import (TransitDeparture, TransitLine, TransitStop, TransitVehicle, day_of_week, load_departures,
                     load_stops)
from .shared.clock import iso, now
from .shared.errors import HttpError, ValidationFailed
from .shared.geo import city_eta, distance
from .shared.http import endpoint, header, inputs, route
from .shared.php import php_round, respond
from .shared.validation import validate
from .taxi import MESSAGES, point

INF = math.inf


# ------------------------------------------------------------ line progress
MAX_OFF_ROUTE_M = 600


def progress(stops, lat, lng):
    """Where a vehicle is along its line, in minutes from the first stop (None when off-route)."""
    if len(stops) < 2:
        return None
    cos = math.cos(math.radians(lat))

    def xy(la, lo):
        return lo * 111320 * cos, la * 110540

    px, py = xy(lat, lng)
    best, best_d = None, INF
    for i in range(len(stops) - 1):
        ax, ay = xy(stops[i]["lat"], stops[i]["lng"])
        bx, by = xy(stops[i + 1]["lat"], stops[i + 1]["lng"])
        dx, dy = bx - ax, by - ay
        length_sq = dx * dx + dy * dy
        t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / length_sq)) if length_sq > 0 else 0
        d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
        if d < best_d:
            best_d = d
            best = stops[i]["minutes"] + t * (stops[i + 1]["minutes"] - stops[i]["minutes"])
    return best if best_d <= MAX_OFF_ROUTE_M else None


def minutes_to(prog, stop_minutes):
    """Minutes until the vehicle reaches a stop, or None if it already passed it."""
    left = stop_minutes - prog
    if left < -0.5:
        return None
    return int(max(0, php_round(left)))


def route_of(line):
    return [{"lat": s.lat, "lng": s.lng, "minutes": s.minutes} for s in line.stops]


def stop_json(s):
    return {"id": s.id, "name": s.name, "city": s.city, "lat": s.lat, "lng": s.lng}


def at_time(day, t):
    """Carbon's ->startOfDay()->setTimeFromTimeString()."""
    return datetime(day.year, day.month, day.day, t.hour, t.minute, t.second)


# ---------------------------------------------------------------- planner
MAX_WALK_M = 1000
MAX_TRANSFER_WALK_M = 300
MAX_TAXI_ACCESS_M = 20000
WALK_M_PER_MIN = 75
MAX_WALK_INSTEAD_MIN = 40
SLOWER_THAN_BEST_MIN = 20
DEFAULT_WAIT = {TransitLine.MICROBUS: 6, TransitLine.CITY_BUS: 10}
MAX_RIDES = 3


def _sum_minutes(legs):
    return int(sum(l["minutes"] + (l.get("wait_min") or 0) for l in legs))


def _option(legs):
    rides = [l for l in legs if l["type"] == "ride"]
    return {
        "total_min": _sum_minutes(legs),
        "walk_m": sum(l["distance_m"] for l in legs if l["type"] == "walk"),
        "fare": sum(l["line"]["fare"] for l in rides),
        "transfers": max(0, len(rides) - 1),
        "legs": list(legs),
    }


def _ends(line):
    import re
    name = re.sub(r"^باص\s*(المطار:\s*)?", "", line.name)
    return "|".join(sorted(p.strip() for p in re.split(r"\s*–\s*", name)))


class TripPlanner:
    """Walk to a stop, ride, maybe change, walk to the destination (a small RAPTOR fallback)."""

    def __init__(self):
        self.access_cache = {}
        self.wait_cache = {}

    def plan(self, from_lat, from_lng, to_lat, to_lng, limit=3):
        lines = list(TransitLine.objects.filter(is_active=True))
        load_stops(lines)
        load_departures(lines)
        self.live = {}
        for v in TransitVehicle.objects.live():
            self.live.setdefault(v.line_id, []).append(v)
        a = {"lat": from_lat, "lng": from_lng}
        b = {"lat": to_lat, "lng": to_lng}

        options = []
        for line in lines:
            for r in self._rides(line, a, b):
                options.append(_option([r[0], r[1], r[2]]))
        for legs in self._transfers(lines, a, b):
            options.append(_option(legs))
        city = [o for o in options
                if all(l["line"]["type"] != TransitLine.INTERCITY for l in o["legs"] if l["type"] == "ride")]
        if not city:
            legs = self._rounds(lines, a, b)
            if legs:
                options.append(_option(legs))

        # On a short trip riding has to beat walking; long trips always get options.
        walk_all = self._walk_leg(a, b, distance(from_lat, from_lng, to_lat, to_lng))["minutes"]
        if walk_all <= MAX_WALK_INSTEAD_MIN:
            options = [o for o in options if o["total_min"] < walk_all]
        if not options:
            return []
        best = min(o["total_min"] for o in options)
        options = sorted((o for o in options if o["total_min"] <= best + SLOWER_THAN_BEST_MIN), key=lambda o: o["total_min"])
        seen, out = set(), []
        for o in options:
            key = ">".join(str(l["line"]["id"]) for l in o["legs"] if l["type"] == "ride")
            if key in seen:
                continue
            seen.add(key)
            out.append(o)
        by_id = {line.id: line for line in lines}
        return [self._with_paths(o, by_id) for o in out[:limit]]

    def _with_paths(self, option, by_id):
        for leg in option["legs"]:
            if leg["type"] == "ride":
                line = by_id[leg["line"]["id"]]
                board = next(s for s in line.stops if s.id == leg["board"]["id"])
                alight = next(s for s in line.stops if s.id == leg["alight"]["id"])
                leg["path"] = line.path_between(board, alight)
        return option

    def _rides(self, line, a, b):
        stops = line.stops
        intercity = line.type == TransitLine.INTERCITY
        result = []
        for i, board in enumerate(stops):
            access = self._access(a, board, intercity)
            if not access:
                continue
            for j in range(i + 1, len(stops)):
                egress = self._access(stops[j], b, intercity)
                if not egress:
                    continue
                leg = self._ride_leg(line, i, j, access["minutes"])
                if leg:
                    result.append((access, leg, egress))
        result.sort(key=lambda r: _sum_minutes(r))
        return result[:1]

    def _transfers(self, lines, a, b):
        city = [line for line in lines if line.type != TransitLine.INTERCITY]
        found = []
        for first in city:
            s1 = first.stops
            for i, board in enumerate(s1):
                access = self._access(a, board, False)
                if not access:
                    continue
                for second in city:
                    # Same line, or its way back: riding past and returning is never sensible.
                    if second.id == first.id or (first.code and first.code == second.code) or _ends(first) == _ends(second):
                        continue
                    s2 = second.stops
                    for x in range(i + 1, len(s1)):
                        for k, change in enumerate(s2):
                            gap = self._distance(s1[x], change)
                            if gap > MAX_TRANSFER_WALK_M:
                                continue
                            for m in range(k + 1, len(s2)):
                                egress = self._access(s2[m], b, False)
                                if not egress:
                                    continue
                                leg1 = self._ride_leg(first, i, x, access["minutes"])
                                if not leg1:
                                    continue
                                walk = self._walk_leg(s1[x], change, gap) if gap > 30 else None
                                reach = access["minutes"] + leg1["wait_min"] + leg1["minutes"] + (walk["minutes"] if walk else 0)
                                leg2 = self._ride_leg(second, k, m, reach)
                                if not leg2:
                                    continue
                                found.append([l for l in (access, leg1, walk, leg2, egress) if l])
        found.sort(key=_sum_minutes)
        return found[:3]

    def _rounds(self, lines, a, b):
        city = [line for line in lines if line.type != TransitLine.INTERCITY]
        stops = {}
        for line in city:
            for s in line.stops:
                if s.id in stops:
                    stops[s.id] = s  # keyBy keeps the first position, the last value
                else:
                    stops[s.id] = s
        label = {}
        for sid, stop in stops.items():
            walk = self._access(a, stop, False)
            if walk:
                label[sid] = (walk["minutes"], [walk])
        best_at = {sid: v[0] for sid, v in label.items()}
        best = None
        rnd = 1
        while rnd <= MAX_RIDES and label:
            nxt = {}
            for line in city:
                seq = line.stops
                boarded = None  # (tRef, index, arrive, legs)
                for j, stop in enumerate(seq):
                    if boarded:
                        arrive = boarded[0] + stop.minutes
                        if arrive < best_at.get(stop.id, INF) and arrive < (nxt[stop.id][0] if stop.id in nxt else INF):
                            leg = self._ride_leg(line, boarded[1], j, int(php_round(boarded[2])))
                            if leg:
                                nxt[stop.id] = (arrive, [*boarded[3], leg])
                    if stop.id in label and j < len(seq) - 1:
                        at = label[stop.id][0]
                        wait = self._wait(line, stop.minutes, int(php_round(at)))[0]
                        if wait is not None:
                            t_ref = at + wait - stop.minutes
                            if not boarded or t_ref < boarded[0]:
                                boarded = (t_ref, j, at, label[stop.id][1])
            # Change lines on foot between nearby stops.
            walked = {}
            for sid, (t, legs) in nxt.items():
                for sid2, stop2 in stops.items():
                    if sid2 == sid:
                        continue
                    gap = self._distance(stops[sid], stop2)
                    if gap > MAX_TRANSFER_WALK_M:
                        continue
                    walk = self._walk_leg(stops[sid], stop2, gap)
                    t2 = t + walk["minutes"]
                    if t2 < (nxt[sid2][0] if sid2 in nxt else INF) and t2 < (walked[sid2][0] if sid2 in walked else INF):
                        walked[sid2] = (t2, [*legs, walk])
            merged = dict(walked)  # PHP's $walked + $next
            for sid, v in nxt.items():
                if sid not in merged:
                    merged[sid] = v
            nxt = merged
            for sid, (t, legs) in nxt.items():
                best_at[sid] = min(best_at.get(sid, INF), t)
                if legs[-1]["type"] != "ride":
                    continue
                egress = self._access(stops[sid], b, False)
                if egress:
                    total = t + egress["minutes"]
                    if not best or total < best[0]:
                        best = (total, [*legs, egress])
            label = nxt
            rnd += 1
        return best[1] if best else None

    def _key(self, p):
        return f"s{p.id}" if isinstance(p, TransitStop) else f"p{p['lat']},{p['lng']}"

    def _access(self, a, b, taxi_allowed):
        key = f"{self._key(a)}>{self._key(b)}|{int(taxi_allowed)}"
        if key not in self.access_cache:
            self.access_cache[key] = self._compute_access(a, b, taxi_allowed)
        return self.access_cache[key]

    def _compute_access(self, a, b, taxi_allowed):
        meters = self._distance(a, b)
        if meters <= MAX_WALK_M:
            return self._walk_leg(a, b, meters)
        if taxi_allowed and meters <= MAX_TAXI_ACCESS_M:
            return {"type": "taxi", "from": self._point(a), "to": self._point(b),
                    "distance_m": int(php_round(meters * 1.3)), "minutes": int(math.ceil(city_eta(meters) / 60))}
        return None

    def _walk_leg(self, a, b, meters):
        road = meters * 1.25  # streets aren't straight lines
        return {"type": "walk", "from": self._point(a), "to": self._point(b),
                "distance_m": int(php_round(road)), "minutes": int(max(1, math.ceil(road / WALK_M_PER_MIN)))}

    def _ride_leg(self, line, i, j, arrive_in):
        stops = line.stops
        board, alight = stops[i], stops[j]
        wait, plate, departs = self._wait(line, board.minutes, arrive_in)
        if wait is None:
            return None
        return {
            "type": "ride",
            "line": line.summary(),
            "board": self._stop(board),
            "alight": self._stop(alight),
            "stops": j - i,
            "path": None,  # filled for the chosen options only (withPaths)
            "minutes": alight.minutes - board.minutes,
            "wait_min": wait,
            "next_plate": plate,
            "departs_at": departs,
        }

    def _wait(self, line, board_min, arrive_in):
        key = f"{line.id}:{board_min}:{arrive_in}"
        if key not in self.wait_cache:
            self.wait_cache[key] = self._compute_wait(line, board_min, arrive_in)
        return self.wait_cache[key]

    def _compute_wait(self, line, board_min, arrive_in):
        if line.type == TransitLine.INTERCITY:
            t = now()
            day = t.replace(hour=0, minute=0, second=0)
            times = sorted(at_time(day, d.departs_at) + timedelta(minutes=board_min)
                           for d in line.departures if d.runs_on(day_of_week(t)))
            nxt = next((x for x in times if x >= t + timedelta(minutes=arrive_in)), None)
            if nxt is None:
                return None, None, None  # nothing left today
            return int(php_round((nxt - t).total_seconds() / 60 - arrive_in)), None, iso(nxt)
        stops = route_of(line)
        best = None
        for vehicle in self.live.get(line.id, []):
            p = progress(stops, vehicle.lat, vehicle.lng)
            eta = None if p is None else minutes_to(p, board_min)
            if eta is not None and eta >= arrive_in and (best is None or eta < best[0]):
                best = (eta, vehicle.plate_number)
        if best:
            return best[0] - arrive_in, best[1], None
        return DEFAULT_WAIT.get(line.type, 10), None, None

    def _distance(self, a, b):
        a, b = self._point(a), self._point(b)
        return distance(a["lat"], a["lng"], b["lat"], b["lng"])

    @staticmethod
    def _point(p):
        if isinstance(p, TransitStop):
            return {"lat": p.lat, "lng": p.lng, "label": p.name}
        return {"lat": p["lat"], "lng": p["lng"], "label": p.get("label")}

    @staticmethod
    def _stop(s):
        return {"id": s.id, "name": s.name, "lat": s.lat, "lng": s.lng}


# ------------------------------------------------------------------ views
def _lines_of_stops(stop_ids, active_only=True):
    """$stop->lines (belongsToMany): lines through each stop, in the database's order."""
    if not stop_ids:
        return {}
    sql = ('SELECT l.id, tls.stop_id FROM transit_lines l INNER JOIN transit_line_stops tls ON l.id = tls.line_id '
           'WHERE tls.stop_id IN (%s)' % ",".join(["%s"] * len(stop_ids)))
    if active_only:
        sql += " AND l.is_active = true"
    with connection.cursor() as c:
        c.execute(sql, list(stop_ids))
        rows = c.fetchall()
    lines = {line.id: line for line in TransitLine.objects.filter(id__in={r[0] for r in rows})}
    out = {sid: [] for sid in stop_ids}
    for line_id, stop_id in rows:
        out[stop_id].append(lines[line_id])
    return out


@endpoint(throttle=120)
def nearby(request):
    """Stops around a point, nearest first, with the lines that serve them."""
    data = inputs(request)
    validate(data, {**point(), "radius": ["nullable", "integer", "between:100,5000"]}, MESSAGES)
    lat, lng = float(data["lat"]), float(data["lng"])
    radius = int(float(data.get("radius") or 1000))
    d_lat = radius / 111000
    d_lng = radius / (111000 * math.cos(math.radians(lat)))
    stops = list(TransitStop.objects.filter(lat__range=(lat - d_lat, lat + d_lat), lng__range=(lng - d_lng, lng + d_lng)))
    lines = _lines_of_stops([s.id for s in stops])
    found = []
    for s in stops:
        item = {**stop_json(s), "distance_m": int(php_round(distance(lat, lng, s.lat, s.lng))),
                "lines": [line.summary() for line in lines[s.id]]}
        if item["distance_m"] <= radius and item["lines"]:
            found.append(item)
    found.sort(key=lambda s: s["distance_m"])
    return respond({"stops": found[:30]})


def _upcoming(line, offset, limit):
    t = now()
    today = t.replace(hour=0, minute=0, second=0)
    out = []
    for d in line.departures:
        if not d.runs_on(day_of_week(today)):
            continue
        at = at_time(today, d.departs_at) + timedelta(minutes=offset)
        if at >= t:
            out.append({"line": line.summary(), "departs_at": iso(at)})
    return out[:limit]


@endpoint(throttle=120, bind={"stop": TransitStop})
def stop(request, stop):
    """A stop with live arrivals (and today's departures for intercity lines)."""
    lines = _lines_of_stops([stop.id])[stop.id]
    load_stops(lines)
    arrivals, departures = [], []
    for line in lines:
        here = next(s for s in line.stops if s.id == stop.id)
        if here.position == line.stops[-1].position:
            continue  # nobody boards at the last stop
        stops = route_of(line)
        for v in TransitVehicle.objects.live().filter(line_id=line.id):
            p = progress(stops, v.lat, v.lng)
            eta = None if p is None else minutes_to(p, here.minutes)
            if eta is not None:
                arrivals.append({"line": line.summary(), "plate": v.plate_number, "eta_min": eta, "lat": v.lat, "lng": v.lng})
        if line.type == TransitLine.INTERCITY:
            departures.extend(_upcoming(line, here.minutes, 4))
    return respond({
        "stop": {**stop_json(stop), "lines": [line.summary() for line in lines]},
        "arrivals": sorted(arrivals, key=lambda a: a["eta_min"]),
        "departures": sorted(departures, key=lambda d: d["departs_at"]),
    })


@endpoint(throttle=120)
def lines(request):
    qs = TransitLine.objects.filter(is_active=True)
    kind = inputs(request).get("type")
    if kind:
        qs = qs.filter(type=kind)
    items = list(qs.order_by("type", "name"))
    load_stops(items)
    # withCount(live vehicles); a GROUP BY can't include the json shape column, so count apart.
    live = dict(TransitVehicle.objects.live().filter(line_id__in=[x.id for x in items])
                .values_list("line_id").annotate(n=Count("id")).values_list("line_id", "n"))
    out = []
    for line in items:
        first, last = (line.stops[0], line.stops[-1]) if line.stops else (None, None)
        out.append({**line.summary(), "from": first.name if first else None, "to": last.name if last else None,
                    "minutes": last.minutes if last else None, "live_vehicles": live.get(line.id, 0)})
    return respond({"lines": out})


@endpoint(throttle=120, bind={"line": TransitLine})
def line(request, line):
    """Route, stops and live vehicles; the app polls this to animate buses."""
    if not line.is_active:
        raise HttpError(404, "")
    stops = route_of(line)
    vehicles = []
    for v in TransitVehicle.objects.live().filter(line_id=line.id):
        p = progress(stops, v.lat, v.lng)
        vehicles.append({"plate": v.plate_number, "lat": v.lat, "lng": v.lng,
                         "progress_min": None if p is None else php_round(p, 1)})
    return respond({"line": {
        **line.summary(),
        "stops": [{**stop_json(s), "minutes": s.minutes} for s in line.stops],
        "vehicles": vehicles,
        "shape": line.shape,
        "verified": line.is_verified(),
        "departures": [d.departs_at.strftime("%H:%M") for d in line.departures] if line.type == TransitLine.INTERCITY else [],
    }})


@endpoint(throttle=120)
def plan(request):
    """Public-transport options from A to B, for the directions panel."""
    data = inputs(request)
    validate(data, {**point("from_"), **point("to_")}, {"*.between": "الخدمة متاحة داخل سوريا فقط.",
                                                        "*.required": "حدد نقطة الانطلاق والوجهة."})
    return respond({"options": TripPlanner().plan(float(data["from_lat"]), float(data["from_lng"]),
                                                  float(data["to_lat"]), float(data["to_lng"]))})


@endpoint(throttle=120)
def cities(request):
    """Cities reachable by intercity lines, for the search form."""
    rows = (TransitStop.objects.filter(line_stops__line__type=TransitLine.INTERCITY, line_stops__line__is_active=True)
            .values_list("city", flat=True).distinct().order_by("city"))
    return respond({"cities": list(rows)})


@endpoint(throttle=120)
def trips(request):
    """Intercity trips from one city to another on a date."""
    data = inputs(request)
    validate(data, {
        "from": ["required", "string", "max:60"],
        "to": ["required", "string", "max:60", "different:from"],
        "date": ["nullable", "date_format:Y-m-d"],
    }, {
        "from.required": "اختر مدينة الانطلاق.",
        "to.required": "اختر الوجهة.",
        "to.different": "الانطلاق والوجهة نفس المدينة.",
        "date.date_format": "التاريخ غير صحيح.",
    })
    t = now()
    today = t.replace(hour=0, minute=0, second=0)
    day = datetime.strptime(data["date"], "%Y-%m-%d") if data.get("date") else today
    if day < today:
        raise ValidationFailed.one("date", "اختر تاريخ اليوم أو بعده.")
    items = list(TransitLine.objects.filter(type=TransitLine.INTERCITY, is_active=True))
    load_stops(items)
    load_departures(items)
    found = []
    for line in items:
        a = next((s for s in line.stops if s.city == data["from"]), None)
        b = next((s for s in line.stops if s.city == data["to"] and a and s.position > a.position), None)
        if not a or not b:
            continue
        for dep in line.departures:
            if not dep.runs_on(day_of_week(day)):
                continue
            start = at_time(day, dep.departs_at)
            leaves = start + timedelta(minutes=a.minutes)
            arrives = start + timedelta(minutes=b.minutes)
            if leaves < t:
                continue
            found.append({
                "line": line.summary(), "from_stop": a.name, "to_stop": b.name,
                "departs_at": iso(leaves), "arrives_at": iso(arrives),
                "duration_min": b.minutes - a.minutes,
                "price": dep.price if dep.price is not None else line.fare,
                "seats": dep.seats,
            })
    found.sort(key=lambda x: x["departs_at"])
    return respond({"trips": found})


# ---------------------------------------------------------------- trackers
def _vehicle(request):
    """The phone (or GPS box) in a bus identifies with its tracker code (X-Vehicle-Code)."""
    vehicle = TransitVehicle.find_by_tracker_code(header(request, "X-Vehicle-Code"))
    if vehicle is None:
        raise HttpError(403, "رمز التتبع غير صحيح. اطلب رمزًا جديدًا من إدارة ترياق.")
    if not vehicle.is_active:
        raise HttpError(403, "هالمركبة موقوفة.")
    return vehicle


@endpoint(throttle=30)
def tracker(request):
    v = _vehicle(request)
    return respond({"vehicle": {"plate": v.plate_number, "type": v.type, "line": v.line.summary() if v.line_id else None}})


@endpoint(throttle=30)
def tracker_location(request):
    v = _vehicle(request)
    data = inputs(request)
    validate(data, {**point(), "speed_kmh": ["nullable", "numeric", "between:0,250"]}, MESSAGES)
    speed = data.get("speed_kmh")
    v.change(lat=float(data["lat"]), lng=float(data["lng"]), speed_kmh=float(speed) if speed is not None else None,
             location_updated_at=now())
    return respond({"ok": True})
