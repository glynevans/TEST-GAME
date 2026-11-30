"""Convert an OpenStreetMap Overpass JSON export into the game's map file.

Usage:  python tools/osm_to_map.py <overpass.json> data/n7_map.json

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


def main(src, dst):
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

    buildings = []
    for w in ways:
        t = w["tags"]
        if "building" not in t:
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
        d, q, road = nearest_on_roads((bx, bz), roads)
        # Front = the box side facing the nearest road.
        to_road = (q[0] - bx, q[1] - bz) if q else (0.0, -1.0)
        ua = (math.cos(ang), math.sin(ang))
        va = (-math.sin(ang), math.cos(ang))
        if abs(to_road[0] * ua[0] + to_road[1] * ua[1]) > abs(to_road[0] * va[0] + to_road[1] * va[1]):
            front = ua if to_road[0] * ua[0] + to_road[1] * ua[1] > 0 else (-ua[0], -ua[1])
            width, depth = ev, eu
        else:
            front = va if to_road[0] * va[0] + to_road[1] * va[1] > 0 else (-va[0], -va[1])
            width, depth = eu, ev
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
        buildings.append({
            "c": [round(bx, 2), round(bz, 2)],
            # Godot yaw so that local -Z points along `front`.
            "yaw": round(math.atan2(-front[0], -front[1]), 4),
            "w": round(width, 2),
            "d": round(depth, 2),
            "levels": levels,
            "kind": t.get("building"),
            "name": t.get("name", ""),
            "fill": round(fill, 2),
            "street": road["name"] if road else "",
            "road_dist": round(d, 1),
            "poly": [[round(x, 2), round(z, 2)] for x, z in poly],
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
    main(sys.argv[1], sys.argv[2])
