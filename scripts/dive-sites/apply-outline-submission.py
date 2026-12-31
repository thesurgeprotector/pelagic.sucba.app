#!/usr/bin/env python3
"""Add outlines drawn in the app to the dive site data.

Reads files from the app's outline tool (Profile > Dive Site Outlines >
Submit; format in PelagicKit OutlineReviewStore.swift, `OutlineSubmission`):

  python3 -I scripts/dive-sites/apply-outline-submission.py <file.json>... [--dry-run]

For each site:
  approved  nothing changes; only listed
  changed   the shape goes into drawn-outlines.json as "editor:<date>" and any
            OpenStreetMap or park outline of the site is dropped. The pin
            moves to the shape's centre, except where the pin means more than
            that: an exact "site" pin, a region, or a site that had a park
            border keeps its own pin while it lies inside the shape
  removed   the outline is dropped; the pin stays where it is

Skipped, and listed: a site whose outline changed since it was drawn
(decisions only apply to what was on screen), a shape that can't be used, and an exact pin that falls
outside the new shape, because one of the two must be wrong.

A dropped OpenStreetMap outline also leaves outline-ids.csv, so
fetch-outlines.py doesn't bring it back. Run make-dive-sites.py after.
"""
import csv
import io
import json
import os
import sys

here = os.path.dirname(os.path.abspath(__file__))
FORMAT, VERSION = "pelagic-outlines", 1


def path(name):
    return os.path.join(here, name)


def read_json(name):
    with open(path(name), encoding="utf-8") as f:
        return json.load(f)


def read_csv(name):
    with open(path(name), encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        return list(reader.fieldnames), list(reader)


def write_csv(name, fields, rows):
    out = io.StringIO()
    w = csv.DictWriter(out, fieldnames=fields, lineterminator="\n")
    w.writeheader()
    w.writerows(rows)
    with open(path(name), "w", encoding="utf-8", newline="") as f:
        f.write(out.getvalue())


def same(a, b):
    return [[[round(v, 5) for v in p] for p in r] for r in a] == [[[round(v, 5) for v in p] for p in r] for r in b]


def problem(rings):
    """Why a drawn outline can't be used, or None."""
    if not rings:
        return "has no shape"
    for ring in rings:
        if not all(len(p) == 2 and -90 <= p[0] <= 90 and -180 <= p[1] <= 180 for p in ring):
            return "has a bad point"
        if len({tuple(p) for p in ring}) < 3 or ring[0] != ring[-1]:
            return "has a shape without 3 different corners, or not closed"
        lons = [p[1] for p in ring]
        if max(lons) - min(lons) > 180:
            return "crosses the 180° line; split it there by hand"
    return None


def inside(row, rings):
    """Even-odd rule, like RegistrySite.outlineContains."""
    y, x = float(row["latitude"]), float(row["longitude"])
    for ring in rings:
        hit = False
        for (y1, x1), (y2, x2) in zip(ring, ring[1:]):
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                hit = not hit
        if hit:
            return True
    return False


def dump(data):
    """One site per line, as fetch-outlines.py writes it."""
    return "{\n" + ",\n".join(json.dumps(k, ensure_ascii=False) + ": " + json.dumps(o, ensure_ascii=False, separators=(",", ":"))
                             for k, o in data.items()) + "\n}\n"


def main():
    args = sys.argv[1:]
    dry = "--dry-run" in args
    args = [a for a in args if a != "--dry-run"]
    if not args or any(a.startswith("-") for a in args):
        sys.exit(__doc__)

    # Later files win, by when each decision was made.
    decisions = {}
    for name in args:
        with open(name, encoding="utf-8") as f:
            submission = json.load(f)
        if submission.get("format") != FORMAT or submission.get("version") != VERSION:
            sys.exit(f"{name}: not a {FORMAT} version {VERSION} file")
        for o in submission["outlines"]:
            key = f"{o['countryCode']}|{o['name']}"
            if key not in decisions or o["decidedAt"] >= decisions[key]["decidedAt"]:
                decisions[key] = o

    fetched, drawn = read_json("outlines.json"), read_json("drawn-outlines.json")
    id_fields, ids = read_csv("outline-ids.csv")
    fields, rows = read_csv("sites.csv")
    by_key = {f"{r['country_code']}|{r['name']}": r for r in rows}

    applied, skipped = [], []
    for key, o in sorted(decisions.items()):
        note = f" (note: {o['note']})" if o.get("note") else ""
        row = by_key.get(key)
        current = (drawn.get(key) or fetched.get(key) or {}).get("rings", [])
        if row is None:
            skipped.append(f"{key}: no such site{note}")
        elif o["decision"] == "approved":
            ok = same(current, o["rings"])
            (applied if ok else skipped).append(f"{key}: approved as it is{note}" if ok else f"{key}: approved, but the outline changed since{note}")
        elif same(current, o["rings"]):
            applied.append(f"{key}: already applied{note}")
        elif not same(current, o["basis"]):
            skipped.append(f"{key}: the outline changed since this was drawn{note}")
        elif o["decision"] == "changed" and problem(o["rings"]):
            skipped.append(f"{key}: the new outline {problem(o['rings'])}{note}")
        elif o["decision"] == "changed" and row["pin"] == "site" and not inside(row, o["rings"]):
            skipped.append(f"{key}: the exact pin is outside the new outline{note}")
        elif o["decision"] == "removed" and "region" in row["types"].split(";"):
            skipped.append(f"{key}: a dive region needs an outline{note}")
        elif o["decision"] in ("changed", "removed"):
            had_park = "park" in fetched.get(key, {})
            was_kept = drawn.get(key, {}).get("keepsPin", False)
            fetched.pop(key, None)
            drawn.pop(key, None)
            ids = [i for i in ids if i["key"] != key]
            if o["decision"] == "changed":
                source = f"editor:{o['decidedAt'][:10]}"
                drawn[key] = {"source": source, "rings": o["rings"]}
                points = [p for ring in o["rings"] for p in ring]
                own = row["pin"] == "site" or had_park or was_kept or "region" in row["types"].split(";")
                if own and inside(row, o["rings"]):
                    drawn[key]["keepsPin"] = True
                    note = f", keeps its own pin{note}"
                else:
                    lats, lons = [p[0] for p in points], [p[1] for p in points]
                    row["latitude"] = f"{(min(lats) + max(lats)) / 2:.5f}"
                    row["longitude"] = f"{(min(lons) + max(lons)) / 2:.5f}"
                    row["pin_source"] = source
                applied.append(f"{key}: new outline, {len(o['rings'])} shape(s), {len(points)} points{note}")
            else:
                applied.append(f"{key}: outline removed{note}")
        else:
            sys.exit(f"{key}: unknown decision {o['decision']!r}")

    if not dry:
        for name, data in (("outlines.json", fetched), ("drawn-outlines.json", drawn)):
            with open(path(name), "w", encoding="utf-8") as f:
                f.write(dump(data))
        write_csv("outline-ids.csv", id_fields, ids)
        write_csv("sites.csv", fields, rows)
    print("\n".join(["Applied:" if not dry else "Would apply:"] + [f"  {a}" for a in applied] + ["Skipped:"] + [f"  {s}" for s in skipped or ["none"]]))


if __name__ == "__main__":
    main()
