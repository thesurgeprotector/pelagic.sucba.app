#!/usr/bin/env python3
"""Builds PelagicKit/Sources/PelagicKit/Resources/CountryOutlines.json, the
country shapes drawn on country stamps (Serge approved bundling Natural Earth,
2026-12-15).

Source: Natural Earth 1:10m Admin 0 Countries (public domain),
https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_admin_0_countries.geojson

Usage: make-country-outlines.py <countries.geojson> <out.json>

Each country (ISO 3166-1 alpha-2) becomes a list of rings in a unit box:
x and y in 0...1, y pointing down, longitude scaled by cos(mid latitude) so the
shape keeps its proportions. Small islands under 1.5% of the largest part are
dropped (at most 12 parts), parts far from the largest one are dropped, and
each ring is simplified (Douglas-Peucker).
"""
import json, math, sys

MIN_SHARE = 0.015
MAX_PARTS = 12
TOLERANCE = 0.006  # of the shape's larger side


# Tighter reach where far parts shrink the main shape: the US stamp shows the
# lower 48 only, big enough to read (Serge, 2026-12-15).
REACH = {"US": 0.2}


def ring_area(r):
    a = 0.0
    for (x1, y1), (x2, y2) in zip(r, r[1:] + r[:1]):
        a += x1 * y2 - x2 * y1
    return abs(a) / 2


def dp(points, tol):
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        s, e = stack.pop()
        (x1, y1), (x2, y2) = points[s], points[e]
        dx, dy = x2 - x1, y2 - y1
        norm = math.hypot(dx, dy) or 1e-12
        best, idx = 0.0, None
        for i in range(s + 1, e):
            px, py = points[i]
            d = abs(dy * px - dx * py + x2 * y1 - y2 * x1) / norm
            if d > best:
                best, idx = d, i
        if idx is not None and best > tol:
            keep[idx] = True
            stack += [(s, idx), (idx, e)]
    return [p for p, k in zip(points, keep) if k]


def main(src, out):
    data = json.load(open(src))
    result = {}
    for f in data["features"]:
        p = f["properties"]
        code = p.get("ISO_A2_EH") if p.get("ISO_A2") in (None, "-99") else p.get("ISO_A2")
        if not code or code == "-99" or len(code) != 2:
            continue
        g = f["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        rings = [poly[0] for poly in polys]  # outer rings only
        lons = [x for r in rings for x, _ in r]
        if max(lons) - min(lons) > 180:  # crosses the date line
            rings = [[(x + 360 if x < 0 else x, y) for x, y in r] for r in rings]
        rings = sorted(rings, key=ring_area, reverse=True)
        largest = ring_area(rings[0])
        rings = [r for r in rings if ring_area(r) >= largest * MIN_SHARE][:MAX_PARTS]
        # Keep the main group: parts near the largest one (drops e.g. Alaska
        # and far-off atolls, so the shape fills the stamp).
        def bbox(r):
            xs, ys = [x for x, _ in r], [y for _, y in r]
            return min(xs), min(ys), max(xs), max(ys)
        bx0, by0, bx1, by1 = bbox(rings[0])
        reach = max(bx1 - bx0, by1 - by0, 1.0) * REACH.get(code, 1.5)
        def near(r):
            x0, y0, x1, y1 = bbox(r)
            cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
            return bx0 - reach <= cx <= bx1 + reach and by0 - reach <= cy <= by1 + reach
        rings = [r for r in rings if near(r)]
        lats = [y for r in rings for _, y in r]
        k = math.cos(math.radians((max(lats) + min(lats)) / 2))
        proj = [[(x * k, -y) for x, y in r] for r in rings]
        xs = [x for r in proj for x, _ in r]
        ys = [y for r in proj for _, y in r]
        minx, miny = min(xs), min(ys)
        side = max(max(xs) - minx, max(ys) - miny) or 1
        w, h = (max(xs) - minx) / side, (max(ys) - miny) / side
        ox, oy = (1 - w) / 2, (1 - h) / 2  # centre in the unit box
        shapes = []
        for r in proj:
            pts = [((x - minx) / side + ox, (y - miny) / side + oy) for x, y in r]
            if pts[0] == pts[-1]:
                pts = pts[:-1]  # closed ring: simplify two open halves
            half = len(pts) // 2
            pts = dp(pts[:half + 1], TOLERANCE)[:-1] + dp(pts[half:], TOLERANCE)
            if len(pts) >= 4:
                shapes.append([[round(x, 3), round(y, 3)] for x, y in pts])
        if shapes and code not in result:
            result[code] = shapes
    json.dump({"source": "Natural Earth 1:10m Admin 0 Countries (public domain)", "countries": dict(sorted(result.items()))},
              open(out, "w"), separators=(",", ":"))
    print(len(result), "countries")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
