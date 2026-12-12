#!/usr/bin/env python3
"""Move each outlined site's pin to the centre of its outline's bounding box
and point pin_source at the outline's OpenStreetMap object (sites.csv).
Park borders (outlines with "park") are skipped: those sites keep their pin.
Run after fetch-outlines.py, then make-dive-sites.py."""
import csv
import io
import json
import os

here = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(here, "outlines.json"), encoding="utf-8") as f:
    outlines = json.load(f)
path = os.path.join(here, "sites.csv")
with open(path, encoding="utf-8", newline="") as f:
    rows = list(csv.DictReader(f))
fields = list(rows[0].keys())
moved = 0
for r in rows:
    o = outlines.get(f"{r['country_code']}|{r['name']}")
    if not o or "park" in o:
        continue
    pts = [p for ring in o["rings"] for p in ring]
    lats, lons = [p[0] for p in pts], [p[1] for p in pts]
    r["latitude"] = f"{(min(lats) + max(lats)) / 2:.4f}"
    r["longitude"] = f"{(min(lons) + max(lons)) / 2:.4f}"
    r["pin_source"] = o["source"]
    moved += 1
out = io.StringIO()
w = csv.DictWriter(out, fieldnames=fields, lineterminator="\n")
w.writeheader()
w.writerows(rows)
with open(path, "w", encoding="utf-8", newline="") as f:
    f.write(out.getvalue())
print(f"{moved} pins centred on their outlines")
