#!/usr/bin/env python3
"""Builds PelagicKit/Sources/PelagicKit/Resources/WorldMap.json: a coarse
world land map for the Stats page's passport card, and each country's
continent for the continent tiles.

Source: Natural Earth 1:10m Admin 0 Countries (public domain), the same file
as scripts/stamps/make-country-outlines.py. Credit: "Made with Natural Earth".

Usage: make-world-map.py <countries.geojson> <out.json>

"land" is a list of rings of [longitude, latitude], simplified to about
0.35 degrees and rounded to 0.1 degree; parts smaller than MIN_AREA square
degrees are dropped. "continents" maps ISO 3166-1 alpha-2 codes to Natural
Earth's CONTINENT field.
"""
import json, math, sys

TOLERANCE = 0.35
MIN_AREA = 0.6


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
    land, continents = [], {}
    for f in data["features"]:
        p = f["properties"]
        code = p.get("ISO_A2")
        if not code or code == "-99":
            code = p.get("ISO_A2_EH")
        if code and code != "-99" and len(code) == 2 and p.get("CONTINENT"):
            continents[code] = p["CONTINENT"]
        g = f["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        for poly in polys:
            ring = [tuple(pt) for pt in poly[0]]
            if ring_area(ring) < MIN_AREA:
                continue
            if ring[0] == ring[-1]:
                ring = ring[:-1]
            half = len(ring) // 2
            simple = dp(ring[: half + 1], TOLERANCE)[:-1] + dp(ring[half:] + ring[:1], TOLERANCE)[:-1]
            if len(simple) < 3:
                continue
            land.append([[round(x, 1), round(y, 1)] for x, y in simple])
    json.dump({"source": "Natural Earth 1:10m Admin 0 Countries (public domain). Made with Natural Earth.",
               "land": land, "continents": dict(sorted(continents.items()))},
              open(out, "w"), separators=(",", ":"))
    print(len(land), "rings,", len(continents), "countries")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
