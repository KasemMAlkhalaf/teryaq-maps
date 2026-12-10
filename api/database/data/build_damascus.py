"""Build damascus_transit.json next to this file.

    python database/data/build_damascus.py

Needs internet (OSRM for drawing lines). Then load it:
    docker compose exec app php artisan teryaq:transit-import damascus

Sources:
  - OpenStreetMap route relations in Damascus (real paths; osm/routes_geom.json)
  - stop coordinates: OSM places + Nominatim, checked by hand (STOPS below)
  - lines not in OSM: commonly known microbus/bus routes, drawn with OSRM
    through their stops; flagged "approximate" until checked on the ground.
"""
import json
import math
import os
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'damascus_transit.json')
# OSM route relations with geometry, from Overpass:
#   relation["type"="route"]["route"~"bus|share_taxi|minibus|trolleybus"](33.40,36.15,33.62,36.42); out geom;
ROUTES_GEOM = os.path.join(HERE, 'osm', 'routes_geom.json')

DAMASCUS, RIF = 'دمشق', 'ريف دمشق'

# name -> (lat, lng, city). Corrected by hand where geocoding was off.
STOPS = {
    'جسر الرئيس': (33.5118, 36.2912, DAMASCUS),
    'البرامكة': (33.5060, 36.2870, DAMASCUS),
    'ساحة الأمويين': (33.5138, 36.2765, DAMASCUS),
    'الجمارك': (33.5105, 36.2783, DAMASCUS),
    'كفرسوسة': (33.4985, 36.2805, DAMASCUS),
    'المزة أوتستراد': (33.5047, 36.2602, DAMASCUS),
    'الشيخ سعد': (33.5064, 36.2578, DAMASCUS),
    'المزة 86': (33.5056, 36.2437, DAMASCUS),
    'المزة فيلات غربية': (33.4919, 36.2391, DAMASCUS),
    'الربوة': (33.5249, 36.2496, DAMASCUS),
    'مشروع دمر': (33.5258, 36.2205, DAMASCUS),
    'دمر البلد': (33.5388, 36.2371, DAMASCUS),
    'الهامة': (33.5578, 36.2237, RIF),
    'قدسيا': (33.5475, 36.2157, RIF),
    'ضاحية قدسيا': (33.5386, 36.1920, RIF),
    'المالكي': (33.5183, 36.2712, DAMASCUS),
    'أبو رمانة': (33.5186, 36.2815, DAMASCUS),
    'الروضة': (33.5211, 36.2828, DAMASCUS),
    'الشعلان': (33.5182, 36.2904, DAMASCUS),
    'عرنوس': (33.5212, 36.2909, DAMASCUS),
    'الجسر الأبيض': (33.5256, 36.2897, DAMASCUS),
    'المهاجرين': (33.5265, 36.2785, DAMASCUS),
    'الشيخ محي الدين': (33.5297, 36.2898, DAMASCUS),
    'ساحة شمدين': (33.5346, 36.2945, DAMASCUS),
    'ركن الدين': (33.5400, 36.2988, DAMASCUS),
    'ساحة الميسات': (33.5283, 36.2937, DAMASCUS),
    'المزرعة': (33.5241, 36.2972, DAMASCUS),
    'السبع بحرات': (33.5206, 36.2961, DAMASCUS),
    'شارع الثورة': (33.5175, 36.3010, DAMASCUS),
    'المرجة': (33.5127, 36.2980, DAMASCUS),
    'الحجاز': (33.5112, 36.2949, DAMASCUS),
    'المجتهد': (33.5004, 36.2960, DAMASCUS),
    'باب سريجة': (33.5055, 36.2961, DAMASCUS),
    'باب مصلى': (33.4989, 36.3005, DAMASCUS),
    'الميدان': (33.4933, 36.2969, DAMASCUS),
    'الزاهرة': (33.4910, 36.3058, DAMASCUS),
    'نهر عيشة': (33.4854, 36.2887, DAMASCUS),
    'القدم': (33.4745, 36.2893, DAMASCUS),
    'التضامن': (33.4771, 36.3135, DAMASCUS),
    'دف الشوك': (33.4832, 36.3103, DAMASCUS),
    'الشاغور': (33.4887, 36.3148, DAMASCUS),
    'الدويلعة': (33.5016, 36.3274, DAMASCUS),
    'الطبالة': (33.5016, 36.3208, DAMASCUS),
    'باب شرقي': (33.5090, 36.3180, DAMASCUS),
    'باب توما': (33.5137, 36.3152, DAMASCUS),
    'القصاع': (33.5187, 36.3161, DAMASCUS),
    'العباسيين': (33.5229, 36.3200, DAMASCUS),
    'القصور': (33.5248, 36.3143, DAMASCUS),
    'ساحة التحرير': (33.5185, 36.3120, DAMASCUS),
    'جوبر': (33.5278, 36.3342, DAMASCUS),
    'القابون': (33.5437, 36.3390, DAMASCUS),
    'كراج البولمان': (33.5389, 36.3384, DAMASCUS),
    'مساكن برزة': (33.5444, 36.3205, DAMASCUS),
    'برزة البلد': (33.5519, 36.3260, DAMASCUS),
    'حي المنارة': (33.5509, 36.3087, DAMASCUS),
    'جرمانا': (33.4864, 36.3483, RIF),
    'ببيلا': (33.4684, 36.3311, RIF),
    'السيدة زينب': (33.4465, 36.3362, RIF),
    'السومرية': (33.4801, 36.2100, DAMASCUS),
    'سوق الحميدية': (33.5111, 36.3032, DAMASCUS),
    'جديدة عرطوز': (33.4385, 36.1630, RIF),
    'الصناعة': (33.5159, 36.3189, DAMASCUS),
}

MICRO, BUS = 'microbus', 'city_bus'
MICRO_OP, BUS_OP = 'سرافيس دمشق', 'النقل الداخلي'

# Lines without OSM geometry: commonly known routes, approximate.
# (name, type, colour, fare, stops)  -- both directions are generated.
KNOWN = [
    ('مهاجرين – صناعة', MICRO, '#AD1457', 20,
     ['المهاجرين', 'الجسر الأبيض', 'عرنوس', 'السبع بحرات', 'شارع الثورة', 'باب توما', 'الصناعة']),
    ('ركن الدين – جسر الرئيس', MICRO, '#6A1B9A', 20,
     ['ركن الدين', 'ساحة شمدين', 'الشيخ محي الدين', 'ساحة الميسات', 'الجسر الأبيض', 'عرنوس', 'الشعلان', 'جسر الرئيس']),
    ('برزة – جسر الرئيس', MICRO, '#283593', 20,
     ['برزة البلد', 'مساكن برزة', 'القصور', 'ساحة التحرير', 'السبع بحرات', 'جسر الرئيس']),
    ('مساكن برزة – شارع الثورة', MICRO, '#1565C0', 20,
     ['حي المنارة', 'مساكن برزة', 'القصور', 'ساحة التحرير', 'شارع الثورة']),
    ('دمر – جسر الرئيس', MICRO, '#00695C', 20,
     ['مشروع دمر', 'دمر البلد', 'الربوة', 'ساحة الأمويين', 'الجمارك', 'جسر الرئيس']),
    ('قدسيا – جسر الرئيس', MICRO, '#2E7D32', 25,
     ['ضاحية قدسيا', 'قدسيا', 'الهامة', 'دمر البلد', 'الربوة', 'ساحة الأمويين', 'جسر الرئيس']),
    ('مزة 86 – جسر الرئيس', MICRO, '#EF6C00', 20,
     ['المزة 86', 'الشيخ سعد', 'المزة أوتستراد', 'ساحة الأمويين', 'البرامكة', 'جسر الرئيس']),
    ('كفرسوسة – جسر الرئيس', MICRO, '#F9A825', 20,
     ['المزة فيلات غربية', 'كفرسوسة', 'البرامكة', 'جسر الرئيس']),
    ('جرمانا – باب توما', MICRO, '#4E342E', 20,
     ['جرمانا', 'الدويلعة', 'الطبالة', 'باب شرقي', 'باب توما']),
    ('جرمانا – البرامكة', MICRO, '#795548', 25,
     ['جرمانا', 'الدويلعة', 'الشاغور', 'الزاهرة', 'باب مصلى', 'البرامكة']),
    ('دويلعة – جسر الرئيس', MICRO, '#5D4037', 20,
     ['الدويلعة', 'الطبالة', 'الشاغور', 'باب مصلى', 'المجتهد', 'البرامكة', 'جسر الرئيس']),
    ('قابون – جسر الرئيس', MICRO, '#37474F', 20,
     ['كراج البولمان', 'القابون', 'جوبر', 'العباسيين', 'ساحة التحرير', 'شارع الثورة', 'المرجة', 'جسر الرئيس']),
    ('زاهرة – جسر الرئيس', MICRO, '#C62828', 20,
     ['الزاهرة', 'الميدان', 'باب مصلى', 'المجتهد', 'باب سريجة', 'المرجة', 'جسر الرئيس']),
    ('قدم – باب مصلى', MICRO, '#D84315', 20,
     ['القدم', 'نهر عيشة', 'الميدان', 'باب مصلى']),
    ('تضامن – البرامكة', MICRO, '#8E24AA', 20,
     ['التضامن', 'دف الشوك', 'الزاهرة', 'باب مصلى', 'المجتهد', 'البرامكة']),
    ('السيدة زينب – باب مصلى', MICRO, '#00838F', 30,
     ['السيدة زينب', 'ببيلا', 'الزاهرة', 'باب مصلى']),
    # The northern and southern rings link neighbourhoods without going via the centre.
    ('ركن الدين – القابون', MICRO, '#3949AB', 20,
     ['ركن الدين', 'حي المنارة', 'مساكن برزة', 'برزة البلد', 'القابون']),
    ('كفرسوسة – جرمانا', MICRO, '#00897B', 25,
     ['كفرسوسة', 'نهر عيشة', 'الميدان', 'الزاهرة', 'الشاغور', 'الدويلعة', 'جرمانا']),
    ('باص باب مصلى – ركن الدين', BUS, '#0B7A6E', 10,
     ['باب مصلى', 'المجتهد', 'البرامكة', 'جسر الرئيس', 'المرجة', 'شارع الثورة', 'ساحة شمدين', 'ركن الدين']),
    ('باص المزة – العباسيين', BUS, '#00796B', 10,
     ['المزة 86', 'الشيخ سعد', 'المزة أوتستراد', 'ساحة الأمويين', 'المالكي', 'الروضة', 'الجسر الأبيض',
      'ساحة الميسات', 'المزرعة', 'القصور', 'العباسيين']),
]

# OSM route relations to import with their real path: id -> (name, type, colour, fare)
OSM = {
    4108101: ('مزة جبل – كراجات', MICRO, '#E65100', 20),
    4108338: ('كراجات – مزة جبل', MICRO, '#E65100', 20),
    4110300: ('المواساة – باب توما', MICRO, '#0277BD', 20),
    4110558: ('سوق الحميدية – الميدان', MICRO, '#558B2F', 15),
    4110592: ('الميدان – سوق الحميدية', MICRO, '#558B2F', 15),
    4113584: ('سومرية – ثورة', MICRO, '#9E9D24', 25),
    4113624: ('ثورة – سومرية', MICRO, '#9E9D24', 25),
    20148903: ('البرامكة – جديدة عرطوز', MICRO, '#827717', 30),
    4111623: ('باص المطار: البرامكة – المطار', BUS, '#1A237E', 40),
    4111655: ('باص المطار: المطار – البرامكة', BUS, '#1A237E', 40),
}
# Extra named ends for OSM lines whose start/end isn't a known stop.
OSM_ENDS = {
    4108101: ('المزة جبل', None),
    4108338: (None, 'المزة جبل'),
    4110300: ('مشفى المواساة', 'باب توما'),
    4110558: ('سوق الحميدية', 'الميدان'),
    4110592: ('الميدان', 'سوق الحميدية'),
}
# OSM relations whose ways are out of order: keep the line, redraw through these stops.
OSM_OVERRIDE = {
    20148903: ['البرامكة', 'المزة أوتستراد', 'المزة فيلات غربية', 'السومرية', 'جديدة عرطوز'],
    4111623: ['البرامكة', 'المجتهد', 'الزاهرة', 'مطار دمشق الدولي'],
    4111655: ['مطار دمشق الدولي', 'الزاهرة', 'المجتهد', 'البرامكة'],
}
STOPS['مطار دمشق الدولي'] = (33.4114, 36.5156, RIF)

MICRO_KMH, BUS_KMH = 18.0, 15.0  # average incl. stops and traffic


def dist(a, b):
    r = 6371000
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * r * math.asin(min(1, math.sqrt(h)))


def chain(ways):
    """Order the member ways' points into one polyline."""
    segs = [[(p['lat'], p['lon']) for p in w['geometry']] for w in ways if w.get('geometry')]
    if not segs:
        return []
    line = list(segs[0])
    if len(segs) > 1:
        nxt = segs[1]
        # Flip the first way if it connects by its start.
        if min(dist(line[0], nxt[0]), dist(line[0], nxt[-1])) < min(dist(line[-1], nxt[0]), dist(line[-1], nxt[-1])):
            line.reverse()
    for seg in segs[1:]:
        if dist(line[-1], seg[0]) <= dist(line[-1], seg[-1]):
            line += seg[1:] if dist(line[-1], seg[0]) < 30 else seg
        else:
            seg = seg[::-1]
            line += seg[1:] if dist(line[-1], seg[0]) < 30 else seg
    return line


def along(shape):
    acc = [0.0]
    for i in range(1, len(shape)):
        acc.append(acc[-1] + dist(shape[i - 1], shape[i]))
    return acc


def project(shape, acc, p):
    """(distance from route, metres along route) of point p."""
    best = (1e18, 0.0)
    for i in range(len(shape) - 1):
        a, b = shape[i], shape[i + 1]
        cos = math.cos(math.radians(p[0]))
        ax, ay = a[1] * 111320 * cos, a[0] * 110540
        bx, by = b[1] * 111320 * cos, b[0] * 110540
        px, py = p[1] * 111320 * cos, p[0] * 110540
        dx, dy = bx - ax, by - ay
        L = dx * dx + dy * dy
        t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / L)) if L else 0
        d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
        if d < best[0]:
            best = (d, acc[i] + t * (acc[i + 1] - acc[i]))
    return best


def osrm(points):
    coords = ';'.join(f'{lng},{lat}' for lat, lng in points)
    url = f'https://routing.openstreetmap.de/routed-car/route/v1/driving/{coords}?overview=full&geometries=geojson'
    req = urllib.request.Request(url, headers={'User-Agent': 'teryaq-dev/0.1 (transit data prep)'})
    with urllib.request.urlopen(req, timeout=60) as r:
        data = json.loads(r.read())
    route = data['routes'][0]
    shape = [(c[1], c[0]) for c in route['geometry']['coordinates']]
    time.sleep(1.2)
    return shape, [leg['duration'] for leg in route['legs']], route['distance']


def end_stop(name, point):
    """A line end: the known stop if it's really there, else a stop at the path's end."""
    if name in STOPS and dist(STOPS[name][:2], point) <= 600:
        return name
    label = name if name not in STOPS else f'{name} (موقف الخط)'
    STOPS.setdefault(label, (point[0], point[1], DAMASCUS))
    return label


def thin(shape, min_gap=15):
    out = [shape[0]]
    for p in shape[1:]:
        if dist(out[-1], p) >= min_gap:
            out.append(p)
    if out[-1] != shape[-1]:
        out.append(shape[-1])
    return [[round(a, 6), round(b, 6)] for a, b in out]


lines, used = [], set()


def add_line(name, typ, colour, fare, operator, stops, minutes, shape, source):
    lines.append({
        'name': name, 'type': typ, 'color': colour, 'fare': fare, 'operator': operator,
        'source': source,
        'stops': [{'name': s, 'minutes': m} for s, m in zip(stops, minutes)],
        'shape': thin(shape),
    })
    used.update(stops)


# 1) Real OSM paths, stops snapped onto them.
rel = {e['id']: e for e in json.load(open(ROUTES_GEOM, encoding='utf8'))['elements']}
for rid, (name, typ, colour, fare) in OSM.items():
    op = MICRO_OP if typ == MICRO else BUS_OP
    factor = 1.5 if typ == MICRO else 1.8
    if rid in OSM_OVERRIDE:
        seq = OSM_OVERRIDE[rid]
        shape, legs, _ = osrm([STOPS[n][:2] for n in seq])
        mins, t = [0], 0.0
        for d in legs:
            t += d * factor / 60
            mins.append(round(t))
        print(f'OSM* {name}: redrawn, {len(seq)} stops, {mins[-1]} min :: {" > ".join(seq)}')
        add_line(name, typ, colour, fare, op, seq, mins, shape, f'osm:{rid} (مسار معاد رسمه)')
        continue

    e = rel[rid]
    ways = [m for m in e['members'] if m['type'] == 'way' and m['role'] in ('', 'forward', 'backward')]
    shape = chain(ways)
    acc = along(shape)
    speed = (MICRO_KMH if typ == MICRO else BUS_KMH) / 3.6
    hits = []
    for sname, (lat, lng, _) in STOPS.items():
        d, at = project(shape, acc, (lat, lng))
        if d <= 250:
            hits.append((at, sname))
    hits.sort()
    picked = []
    for at, sname in hits:
        if not picked or at - picked[-1][0] >= 300:
            picked.append((at, sname))
    start_name, end_name = OSM_ENDS.get(rid, (None, None))
    if start_name:
        picked = [p for p in picked if p[0] > 300]
        picked.insert(0, (0.0, end_stop(start_name, shape[0])))
    if end_name:
        picked = [p for p in picked if acc[-1] - p[0] > 300]
        picked.append((acc[-1], end_stop(end_name, shape[-1])))
    names = [n for _, n in picked]

    # Sanity check against the road route through the same stops.
    _, legs, road = osrm([STOPS[n][:2] for n in names])
    if acc[-1] > 1.35 * road:
        shape, _, _ = osrm([STOPS[n][:2] for n in names])
        mins, t = [0], 0.0
        for d in legs:
            t += d * factor / 60
            mins.append(round(t))
        source = f'osm:{rid} (مسار معاد رسمه)'
        print(f'OSM! {name}: OSM path {acc[-1]/1000:.1f} km vs road {road/1000:.1f} km, redrawn')
    else:
        mins = [round((at - picked[0][0]) / speed / 60) for at, _ in picked]
        source = f'osm:{rid}'
    print(f'OSM {name}: {len(names)} stops, {acc[-1]/1000:.1f} km, {mins[-1]} min :: {" > ".join(names)}')
    add_line(name, typ, colour, fare, op, names, mins, shape, source)

# The Jdeidet Artouz line exists one way only in OSM: add the way back.
art = next(l for l in lines if l['source'].startswith('osm:20148903'))
total = art['stops'][-1]['minutes']
lines.append({**art, 'name': 'جديدة عرطوز – البرامكة', 'source': 'osm:20148903 (عكس، مسار معاد رسمه)',
              'stops': [{'name': s['name'], 'minutes': total - s['minutes']} for s in reversed(art['stops'])],
              'shape': art['shape'][::-1]})

# 2) Known lines, drawn with OSRM.
for name, typ, colour, fare, stops in KNOWN:
    for direction, seq in ((name, stops), (' – '.join(reversed(name.replace('باص ', '').split(' – '))), stops[::-1])):
        if typ == BUS and not direction.startswith('باص '):
            direction = 'باص ' + direction
        pts = [(STOPS[s][0], STOPS[s][1]) for s in seq]
        shape, legs, _ = osrm(pts)
        factor = 1.5 if typ == MICRO else 1.8  # stops + traffic vs free-flow
        mins, t = [0], 0.0
        for d in legs:
            t += d * factor / 60
            mins.append(round(t))
        print(f'OSRM {direction}: {len(seq)} stops, {mins[-1]} min')
        add_line(direction, typ, colour, fare, MICRO_OP if typ == MICRO else BUS_OP, seq, mins, shape, 'تقريبي')

stops_out = [{'name': n, 'lat': v[0], 'lng': v[1], 'city': v[2]} for n, v in STOPS.items() if n in used]
json.dump({
    'about': 'شبكة النقل الداخلي في دمشق - بيانات أولية. المسارات ذات المصدر osm من OpenStreetMap '
             '(© OpenStreetMap contributors, ODbL)، والباقي تقريبي بحاجة تحقق ميداني. الأجور افتراضية.',
    'stops': stops_out,
    'lines': lines,
}, open(OUT, 'w', encoding='utf8'), ensure_ascii=False, indent=1)
print(len(stops_out), 'stops,', len(lines), 'lines ->', OUT)
