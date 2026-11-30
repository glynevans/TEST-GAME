"""Convert an OpenStreetMap Overpass JSON export into the game's map file.

Usage:  python tools/osm_to_map.py <ways.json> data/n7_map.json [<pois.json>]

ways.json: highway / building / landuse / leisure ways with their nodes.
pois.json: amenity / shop nodes (their types pick shopfronts; names unused).

Map data (c) OpenStreetMap contributors, ODbL 1.0 (openstreetmap.org/copyright).

Coordinates are metres from ORIGIN: x = east, z = south (Godot -Z is north).
Roads keep their real centre lines; buildings become oriented rectangles
(minimum-area box of the footprint) whose local -Z faces the nearest road,
which is what the game's building builder expects.
"""
import json
import math
import sys

ORIGIN = (51.549394, -0.1289143)      # N7 0HR, Camden Road / York Way
HALF = 150.0                          # keep a 300 m square
LAT_M = 111_132.0
LON_M = 111_320.0 * math.cos(math.radians(ORIGIN[0]))

ROAD_WIDTH = {
    "trunk": 13.0, "primary": 11.0, "primary_link": 7.0, "secondary": 10.0,
    "tertiary": 9.0, "residential": 7.0, "unclassified": 7.0, "service": 5.0,
}
AREA_KINDS = {"grass", "garden", "park", "playground", "pitch", "recreation_ground"}


def to_xz(lat, lon):
    return ((lon - ORIGIN[1]) * LON_M, -(lat - ORIGIN[0]) * LAT_M)


def inside(p, pad=0.0):
    return abs(p[0]) <= HALF + pad and abs(p[1]) <= HALF + pad


def clip_polyline(pts):
    """Split a polyline into the runs that lie inside the square (with the
    crossing points added), so roads end at the map edge."""
    runs, cur = [], []
    for i, p in enumerate(pts):
        if inside(p):
            if not cur and i > 0:
                cur.append(_edge_cross(pts[i - 1], p))
            cur.append(p)
        else:
            if cur:
                cur.append(_edge_cross(cur[-1], p))
                runs.append(cur)
                cur = []
    if cur:
        runs.append(cur)
    return [r for r in runs if len(r) >= 2]


def _edge_cross(a, b):
    # a inside, b outside (or the reverse): binary search the crossing.
    lo, hi = (a, b) if inside(a) else (b, a)
    for _ in range(30):
        m = ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2)
        if inside(m):
            lo = m
        else:
            hi = m
    return lo


def area(poly):
    s = 0.0
    for i in range(len(poly)):
        x1, z1 = poly[i]
        x2, z2 = poly[(i + 1) % len(poly)]
        s += x1 * z2 - x2 * z1
    return abs(s) / 2


def min_box(poly):
    """Minimum-area oriented rectangle: (cx, cz, angle, extent_u, extent_v)."""
    best = None
    n = len(poly)
    for i in range(n):
        x1, z1 = poly[i]
        x2, z2 = poly[(i + 1) % n]
        ang = math.atan2(z2 - z1, x2 - x1)
        c, s = math.cos(ang), math.sin(ang)
        us = [x * c + z * s for x, z in poly]
        vs = [-x * s + z * c for x, z in poly]
        a = (max(us) - min(us)) * (max(vs) - min(vs))
        if best is None or a < best[0]:
            mu, mv = (max(us) + min(us)) / 2, (max(vs) + min(vs)) / 2
            best = (a, mu * c - mv * s, mu * s + mv * c, ang, max(us) - min(us), max(vs) - min(vs))
    return best[1:]


def nearest_on_roads(p, roads):
    best = (1e9, None, None)
    for r in roads:
        pts = r["pts"]
        for i in range(len(pts) - 1):
            ax, az = pts[i]
            bx, bz = pts[i + 1]
            dx, dz = bx - ax, bz - az
            L = dx * dx + dz * dz
            t = 0.0 if L == 0 else max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - az) * dz) / L))
            q = (ax + dx * t, az + dz * t)
            d = math.hypot(p[0] - q[0], p[1] - q[1])
            if d < best[0]:
                best = (d, q, r)
    return best


PAVEMENT = 3.0


def seg_dist(p, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    L = dx * dx + dz * dz
    t = 0.0 if L == 0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / L))
    return math.hypot(p[0] - a[0] - dx * t, p[1] - a[1] - dz * t)


def road_clear(p, roads):
    """How far `p` pokes into a road + pavement band (0 = clear)."""
    worst = 0.0
    for r in roads:
        need = r["width"] / 2 + PAVEMENT
        pts = r["pts"]
        for i in range(len(pts) - 1):
            d = seg_dist(p, pts[i], pts[i + 1])
            worst = max(worst, need - d)
    return worst


def clear_roads(cx, cz, front, width, depth, roads):
    """Shrink an oriented box (front = unit vector of local -Z) until its
    edges keep clear of every road. Returns the new centre and size."""
    right = (-front[1], front[0])
    for _ in range(12):
        sides = {
            "front": [(cx + front[0] * depth / 2 + right[0] * u * width / 2, cz + front[1] * depth / 2 + right[1] * u * width / 2) for u in (-1, -0.5, 0, 0.5, 1)],
            "back": [(cx - front[0] * depth / 2 + right[0] * u * width / 2, cz - front[1] * depth / 2 + right[1] * u * width / 2) for u in (-1, -0.5, 0, 0.5, 1)],
            "left": [(cx - right[0] * width / 2 + front[0] * v * depth / 2, cz - right[1] * width / 2 + front[1] * v * depth / 2) for v in (-1, -0.5, 0, 0.5, 1)],
            "right": [(cx + right[0] * width / 2 + front[0] * v * depth / 2, cz + right[1] * width / 2 + front[1] * v * depth / 2) for v in (-1, -0.5, 0, 0.5, 1)],
        }
        pokes = {k: max(road_clear(p, roads) for p in v) for k, v in sides.items()}
        side = max(pokes, key=pokes.get)
        cut = pokes[side]
        if cut <= 0.05:
            break
        cut += 0.1
        if side in ("front", "back"):
            depth -= cut
            sgn = -1 if side == "front" else 1
            cx += front[0] * sgn * cut / 2
            cz += front[1] * sgn * cut / 2
        else:
            width -= cut
            sgn = 1 if side == "left" else -1
            cx += right[0] * sgn * cut / 2
            cz += right[1] * sgn * cut / 2
        if width < 4.0 or depth < 4.0:
            break
    return cx, cz, width, depth


# Shop / amenity types -> the game's ground-floor uses. Names are never
# copied: the game makes up its own shop names.
POI_USE = {
    "restaurant": "restaurant", "fast_food": "takeaway", "cafe": "cafe",
    "internet_cafe": "cafe", "bakery": "cafe", "pub": "pub", "bar": "pub",
    "convenience": "grocer", "supermarket": "grocer", "deli": "grocer",
    "butcher": "grocer", "alcohol": "grocer", "florist": "grocer",
    "pharmacy": "grocer", "chemist": "grocer", "houseware": "grocer",
    "hardware": "grocer", "hairdresser": "barber", "beauty": "barber",
    "pet_grooming": "barber", "bookmaker": "bets", "amusement_arcade": "bets",
    "clothes": "vintage", "charity": "vintage", "antiques": "vintage",
    "tattoo": "tattoo", "post_office": "bank", "dry_cleaning": "cleaners",
    "shoe_repair": "cleaners", "mobile_phone": "cowork", "copyshop": "cowork",
    "dojo": "cowork", "studio": "cowork",
}


def load_pois(path):
    if not path:
        return []
    data = json.load(open(path, encoding="utf-8"))
    out = []
    for e in data["elements"]:
        t = e.get("tags", {})
        kind = t.get("amenity") or t.get("shop") or t.get("leisure")
        use = POI_USE.get(kind)
        if use and "lat" in e:
            p = to_xz(e["lat"], e["lon"])
            if inside(p, 10.0):
                out.append({"p": p, "use": use, "street": t.get("addr:street", "")})
    return out


def point_in_poly(p, poly):
    x, z = p
    result = False
    for i in range(len(poly)):
        x1, z1 = poly[i]
        x2, z2 = poly[(i + 1) % len(poly)]
        if (z1 > z) != (z2 > z) and x < (x2 - x1) * (z - z1) / (z2 - z1) + x1:
            result = not result
    return result


def dist_to_box(p, cx, cz, front, width, depth):
    right = (-front[1], front[0])
    dx, dz = p[0] - cx, p[1] - cz
    u = abs(dx * right[0] + dz * right[1]) - width / 2
    v = abs(dx * front[0] + dz * front[1]) - depth / 2
    return math.hypot(max(u, 0.0), max(v, 0.0))


VILLA_STREETS = {"Camden Road", "Hilldrop Crescent", "Camden Park Road", "Cliff Road", "Cliff Villas"}


def front_blocked(bx, bz, front, depth, own_id, all_polys):
    for out in (1.5, 3.0):
        p = (bx + front[0] * (depth / 2 + out), bz + front[1] * (depth / 2 + out))
        for wid, poly in all_polys:
            if wid != own_id and point_in_poly(p, poly):
                return True
    return False


def pick_style(t, width, depth, levels, street, street_kind, shops):
    """What the building looks like, from what it is and where it stands:
    parade   Victorian shop parade: shopfront, flats above
    villa    Italianate stucco villa: steps up to a porch, front garden
    terrace  Victorian stock-brick terrace house
    estate   post-war council block: brick, flat roof, window bands
    modern   offices / school / storage: render and ribbon windows
    garage   lock-up garages"""
    kind = t.get("building", "yes")
    big = max(width, depth)
    if kind == "garages":
        return "garage"
    if shops or (kind in ("retail", "commercial") and street_kind in ("primary", "trunk")):
        return "parade"
    if kind in ("school", "service", "commercial", "industrial", "warehouse", "office"):
        return "modern"
    if kind == "apartments" and (big > 22.0 or (levels or 0) >= 5):
        return "estate"
    if kind in ("house", "semidetached_house", "detached") or t.get("house"):
        return "villa" if street in VILLA_STREETS else "terrace"
    if kind == "apartments":
        return "villa" if street in VILLA_STREETS and big < 22.0 else "estate"
    # building=yes: judge by size and street.
    if big > 24.0:
        return "estate"
    if street_kind in ("primary", "trunk") and street not in VILLA_STREETS:
        return "parade"
    return "villa" if street in VILLA_STREETS else "terrace"


def main(src, dst, poi_src=None):
    data = json.load(open(src, encoding="utf-8"))
    nodes = {e["id"]: (e["lat"], e["lon"]) for e in data["elements"] if e["type"] == "node"}
    ways = [e for e in data["elements"] if e["type"] == "way" and "tags" in e]

    roads = []
    for w in ways:
        t = w["tags"]
        kind = t.get("highway")
        if kind not in ROAD_WIDTH or t.get("area") == "yes":
            continue
        if kind == "service" and "name" not in t:
            continue          # car parks and alleys: leave them out
        pts = [to_xz(*nodes[n]) for n in w["nodes"] if n in nodes]
        ids = [n for n in w["nodes"] if n in nodes]
        width = ROAD_WIDTH[kind]
        if "lanes" in t:
            try:
                width = max(width, float(t["lanes"].split(";")[0]) * 3.4)
            except ValueError:
                pass
        for run in clip_polyline(pts):
            # Keep OSM node ids where the point is an original node, so the
            # game can find junctions; edge cut points get id 0.
            run_ids = []
            for p in run:
                k = pts.index(p) if p in pts else -1
                run_ids.append(ids[k] if k >= 0 else 0)
            roads.append({
                "name": t.get("name", ""),
                "kind": kind,
                "width": round(width, 1),
                "oneway": t.get("oneway") in ("yes", "1", "true") or t.get("junction") == "roundabout",
                "pts": [[round(x, 2), round(z, 2)] for x, z in run],
                "ids": run_ids,
            })

    pois = load_pois(poi_src)
    # Every footprint, to check that a front door doesn't open into a
    # neighbour.
    all_polys = []
    for w in ways:
        if "building" in w["tags"]:
            pl = [to_xz(*nodes[n]) for n in w["nodes"] if n in nodes]
            all_polys.append((w["id"], pl))
    buildings = []
    for w in ways:
        t = w["tags"]
        if "building" not in t or t.get("building") in ("shed", "roof"):
            continue
        poly = [to_xz(*nodes[n]) for n in w["nodes"] if n in nodes]
        if len(poly) > 3 and poly[0] == poly[-1]:
            poly = poly[:-1]
        if len(poly) < 3:
            continue
        cx = sum(p[0] for p in poly) / len(poly)
        cz = sum(p[1] for p in poly) / len(poly)
        if not inside((cx, cz), -6.0):
            continue
        bx, bz, ang, eu, ev = min_box(poly)
        if eu * ev < 12.0:
            continue          # sheds
        fill = area(poly) / (eu * ev)
        # Front = the side facing the street in its address (that's where
        # the door is); failing that, the nearest road.
        addr = t.get("addr:street", "")
        d, q, road = nearest_on_roads((bx, bz), [r for r in roads if r["name"] == addr] or roads)
        if d > 45.0:
            d, q, road = nearest_on_roads((bx, bz), roads)
        to_road = (q[0] - bx, q[1] - bz) if q else (0.0, -1.0)
        ua = (math.cos(ang), math.sin(ang))
        va = (-math.sin(ang), math.cos(ang))
        if abs(to_road[0] * ua[0] + to_road[1] * ua[1]) > abs(to_road[0] * va[0] + to_road[1] * va[1]):
            front = ua if to_road[0] * ua[0] + to_road[1] * ua[1] > 0 else (-ua[0], -ua[1])
            width, depth = ev, eu
        else:
            front = va if to_road[0] * va[0] + to_road[1] * va[1] > 0 else (-va[0], -va[1])
            width, depth = eu, ev
        # If the door would open straight into another building (mews and
        # back lanes), turn it to the clear side nearest a road.
        if front_blocked(bx, bz, front, depth, w["id"], all_polys):
            options = [(ua, ev, eu), ((-ua[0], -ua[1]), ev, eu), (va, eu, ev), ((-va[0], -va[1]), eu, ev)]
            best = None
            for f, wd, dp in options:
                if front_blocked(bx, bz, f, dp, w["id"], all_polys):
                    continue
                fp = (bx + f[0] * (dp / 2 + 2.0), bz + f[1] * (dp / 2 + 2.0))
                score = nearest_on_roads(fp, roads)[0]
                if best is None or score < best[0]:
                    best = (score, f, wd, dp)
            if best:
                front, width, depth = best[1], best[2], best[3]
                fp = (bx + front[0] * (depth / 2 + 2.0), bz + front[1] * (depth / 2 + 2.0))
                d, q, road = nearest_on_roads(fp, roads)
        # Keep a pavement between every road and every wall: shrink the
        # box from whichever side pokes into a road (or its pavement).
        bx, bz, width, depth = clear_roads(bx, bz, front, width, depth, roads)
        if width < 4.0 or depth < 4.0:
            continue
        levels = t.get("building:levels")
        try:
            levels = int(float(levels)) if levels else None
        except ValueError:
            levels = None
        roof_levels = t.get("roof:levels", "0")
        roof_levels = int(roof_levels) if str(roof_levels).isdigit() else 0
        street = road["name"] if road else ""
        street_kind = road["kind"] if road else "residential"
        # Shops, pubs and restaurants inside (or right in front of) it.
        right = (-front[1], front[0])
        unit_shops = []
        for poi in pois:
            if point_in_poly(poi["p"], poly) or (
                    poi["street"] in ("", street) and dist_to_box(poi["p"], bx, bz, front, width, depth) < 4.0):
                u = (poi["p"][0] - bx) * right[0] + (poi["p"][1] - bz) * right[1]
                unit_shops.append((u, poi["use"]))
        style = pick_style(t, width, depth, levels, street, street_kind, unit_shops)
        # Long terraces and parades drawn as one outline become one unit per
        # house or shop, so each has its own door and frontage.
        n = 1
        if style in ("parade", "terrace") and width > 11.0:
            n = max(1, int(round(width / (6.5 if style == "parade" else 6.0))))
        unit_w = width / n
        for k in range(n):
            u0 = -width / 2 + unit_w * k
            ucx = bx + right[0] * (u0 + unit_w / 2)
            ucz = bz + right[1] * (u0 + unit_w / 2)
            shops = [use for u, use in unit_shops if u0 - 0.5 <= u < u0 + unit_w + 0.5]
            if style == "parade" and not shops and unit_shops and n == 1:
                shops = [unit_shops[0][1]]
            buildings.append({
                "c": [round(ucx, 2), round(ucz, 2)],
                # Godot yaw so that local -Z points along `front`.
                "yaw": round(math.atan2(-front[0], -front[1]), 4),
                "w": round(unit_w, 2),
                "d": round(depth, 2),
                "levels": levels,
                "roof_levels": roof_levels,
                "kind": t.get("building"),
                "style": style,
                "shop": shops[0] if shops else "",
                "fill": round(fill, 2),
                "street": street,
                "street_kind": street_kind,
                "unit": [k, n],
                "poly": [[round(x, 2), round(z, 2)] for x, z in poly] if k == 0 else [],
            })

    areas = []
    for w in ways:
        t = w["tags"]
        kind = t.get("leisure") or t.get("landuse")
        if kind not in AREA_KINDS:
            continue
        poly = [to_xz(*nodes[n]) for n in w["nodes"] if n in nodes]
        if not any(inside(p) for p in poly):
            continue
        poly = [(max(-HALF, min(HALF, x)), max(-HALF, min(HALF, z))) for x, z in poly]
        areas.append({"kind": kind, "poly": [[round(x, 2), round(z, 2)] for x, z in poly]})

    out = {
        "origin": list(ORIGIN),
        "half": HALF,
        "attribution": "Map data (c) OpenStreetMap contributors, ODbL",
        "roads": roads,
        "buildings": buildings,
        "areas": areas,
    }
    json.dump(out, open(dst, "w", encoding="utf-8"), separators=(",", ":"))
    print("roads %d, buildings %d, areas %d" % (len(roads), len(buildings), len(areas)))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
