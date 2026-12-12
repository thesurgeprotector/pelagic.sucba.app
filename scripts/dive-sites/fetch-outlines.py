#!/usr/bin/env python3
"""Fetch dive site outlines from OpenStreetMap (via Nominatim) into outlines.json.

Input: outline-ids.csv, hand-checked: "CC|Name" -> OpenStreetMap ways/relations
(W123;R456) whose shape is the site's reef, atoll, island or bay. When no such
shape exists, the border of the park or marine protected area the site lies in
is the fallback (Serge, 2026-12-12); its name goes in the park column, and the
app then says the outline is the park's, not the site's.
Output: outlines.json, read by make-dive-sites.py: outer rings as [lat, lon]
pairs, simplified by Nominatim to about 0.0004 degrees (~45 m) and rounded to
4 decimals (~11 m). In multi-part shapes, parts under 6 points (single rocks)
are dropped unless every part is that small. OpenStreetMap data is ODbL: the app credits it.

Then run centre-pins-on-outlines.py and make-dive-sites.py.
Needs network access to nominatim.openstreetmap.org; one request per second at
most, per its usage policy. Python standard library only.
"""
import csv
import json
import os
import sys
import time
import urllib.parse
import urllib.request

here = os.path.dirname(os.path.abspath(__file__))
UA = "dive-site-outline-script/1.0 (one-off registry build)"


def lookup(ids):
    url = "https://nominatim.openstreetmap.org/lookup?" + urllib.parse.urlencode({
        "format": "json", "polygon_geojson": 1, "polygon_threshold": 0.0004, "osm_ids": ",".join(ids)})
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def rings_of(geojson):
    if geojson["type"] == "Polygon":
        polys = [geojson["coordinates"]]
    elif geojson["type"] == "MultiPolygon":
        polys = geojson["coordinates"]
    else:
        return []
    rings = [[[round(lat, 4), round(lon, 4)] for lon, lat in p[0]] for p in polys]
    if len(rings) > 1:
        # Drop single rocks, but keep every part when all are that simple
        # (e.g. a park drawn as boxes, like Mu Ko Similan).
        rings = [r for r in rings if len(r) >= 6] or rings
    for r in rings:
        if r[0] != r[-1]:
            r.append(r[0])
    return rings


def main():
    with open(os.path.join(here, "outline-ids.csv"), encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    wanted = sorted({i for r in rows for i in r["osm_ids"].split(";")})
    shapes = {}
    for start in range(0, len(wanted), 40):
        for e in lookup(wanted[start:start + 40]):
            shapes[e["osm_type"][0].upper() + str(e["osm_id"])] = rings_of(e["geojson"])
        time.sleep(1.1)
    missing = [i for i in wanted if not shapes.get(i)]
    if missing:
        sys.exit(f"no polygon for {missing}")
    kinds = {"W": "way", "R": "relation"}
    out = {}
    for r in rows:
        ids = r["osm_ids"].split(";")
        out[r["key"]] = {
            "source": f"osm:{kinds[ids[0][0]]}/{ids[0][1:]}",
            "rings": [ring for i in ids for ring in shapes[i]],
        }
        if (r.get("park") or "").strip():
            out[r["key"]]["park"] = r["park"].strip()
    with open(os.path.join(here, "outlines.json"), "w", encoding="utf-8") as f:
        f.write("{\n" + ",\n".join(json.dumps(k, ensure_ascii=False) + ": " + json.dumps(out[k], separators=(",", ":"))
                                    for k in sorted(out)) + "\n}\n")
    print(f"{len(out)} outlines, {sum(len(x) for o in out.values() for x in o['rings'])} points")


if __name__ == "__main__":
    main()
