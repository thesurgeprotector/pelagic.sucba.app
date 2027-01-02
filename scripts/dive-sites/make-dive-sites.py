# Builds the dive site registry from sites.csv:
#   rank          place in SCUBA Travel's top 100 (list "top100"); kept for
#                 reference, not shown in the app
#   name, area, state, country_code (ISO 3166-1 alpha-2)
#   latitude, longitude   WGS84, from pin_source
#   pin           how close the pin is to the dive itself:
#                 site   = the site's own coordinates
#                 nearby = the island or reef the site is on
#                 area   = the town, park or region the site is in
#   pin_source    whose coordinates the pin uses: an OpenStreetMap object
#                 ("osm:node/123", "osm:way/123" or "osm:relation/123"; ODbL,
#                 credited in the app), an English Wikipedia title, or a
#                 Wikidata id (Q...), or an https page that publishes the
#                 coordinates (a wreck record, reef list or dive site guide)
#   types         ";"-separated SiteType raw values (PelagicKit DiveSiteRegistry.swift);
#                 may be empty when no source says what kind of dive it is
#   photo_search  Wikimedia Commons search for the site's photo slider, checked
#                 by hand to return photos of the dive itself; empty = no slider
#   lists         other lists the site is in, "id:place;id:place" (LISTS below)
#   A row with a rank is in the "top100" list. Every row is in at least one list.
#
# details.json holds each site's details (description, access, season,
# level, conditions...), keyed "COUNTRY|Name" as in sites.csv. Keys and
# values follow SiteDetails in PelagicKit (SiteDetails.swift); every site's
# details need at least one URL in "sources". Metric: meters and °C.
#
# towns.json (from nearest-towns.py) holds the nearest town, and the state
# where sites.csv leaves it empty. A site without an entry has no city.
#
# Writes:
#   PelagicKit/Sources/PelagicKit/Resources/DiveSites.json   bundled (works offline)
#   supabase/migrations/<name>.sql with --migration <name>: the sites that
#     changed since origin/main's DiveSites.json, as upserts
#
# The seed migration 20261211000200_dive_site_seed.sql is applied (PR 15,
# 2026-12-12) and is never rewritten: later changes go in a new migration per
# batch, e.g. --migration 20261214000000_dive_site_updates (Serge's rule: one
# new file per change, never edit an applied one).
#
# Run from the repository root:
#   python3 -I scripts/dive-sites/make-dive-sites.py --migration <timestamp>_dive_site_updates
#
# Ids are UUID v5 of "site|country_code|name" (lowercased) in NAMESPACE, so
# the app and the database agree. Renaming a site changes its id, and dives
# already linked to the old id lose the link: only rename before release.
import re
import subprocess
import csv, json, os, sys, uuid
from urllib.parse import quote

NAMESPACE = uuid.UUID("0b7e3f52-6c1d-5a4e-9f80-2d6c4b1a7e93")
CHECKED_ON = "2026-12-12"
# Curated lists, in the order the app shows them. The place on each list is
# kept in sites.csv for reference; the app shows only membership.
LISTS = [
    {"id": "top100", "title": "SCUBA Travel: the World's Top 100 Dive Sites (reader vote, 2026)",
     "shortTitle": "SCUBA Travel Top 100", "url": "https://scubatravel.co.uk/topdiveslong.html"},
    {"id": "scubadiving100", "title": "Scuba Diving magazine: the 100 Best Scuba Diving Sites on the Planet (2018)",
     "shortTitle": "Scuba Diving 100 Best", "url": "https://www.scubadiving.com/de/100-best-scuba-diving-sites-planet"},
    {"id": "natgeo21", "title": "National Geographic: The best dive sites around the world (2019)",
     "shortTitle": "Nat Geo Best Dive Sites", "url": "https://www.nationalgeographic.com/travel/article/best-dive-sites"},
]
LIST = LISTS[0]
LIST_BY_ID = {l["id"]: l for l in LISTS}
TYPES = {"reef", "wall", "wreck", "drift", "pinnacle", "seamount", "cave", "cenote", "blue_hole",
         "fissure", "fresh_water", "night", "pelagics", "pier", "channel", "pass", "atoll",
         "marine_park", "sandbar", "region"}
PINS = {"site", "nearby", "area"}
DETAIL_KEYS = {
    "summary": str, "commonlySeen": list, "access": list, "bestMonths": list, "yearRound": bool,
    "level": str, "specialties": list, "depthMinMeters": (int, float), "depthMaxMeters": (int, float),
    "waterTempMinC": (int, float), "waterTempMaxC": (int, float), "visibilityMinMeters": (int, float),
    "visibilityMaxMeters": (int, float), "current": str, "nitroxRecommended": bool, "hazards": list,
    "entryNotes": str, "parkRules": str, "gettingThere": str, "diveShops": list, "spots": list, "sources": list,
}
ACCESS = {"shore", "boat", "liveaboard"}
LEVELS = {"open_water", "advanced", "tech"}
SPECIALTIES = {"deep", "wreck", "drift", "night", "cavern", "cave", "dry_suit", "nitrox", "boat", "altitude", "sidemount"}
CURRENTS = {"none", "mild", "moderate", "strong", "variable"}

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))


def site_id(country, name):
    return str(uuid.uuid5(NAMESPACE, f"site|{country}|{name}".lower()))


def source_url(ref):
    # Coordinates the app's own team confirmed (Serge, from his own sources),
    # e.g. "editor:2026-12-12". Kept as a non-link source the app labels.
    if ref.startswith("editor:"):
        day = ref[7:]
        if len(day) != 10 or day[4] != "-" or day[7] != "-" or not day.replace("-", "").isdigit():
            sys.exit(f"bad editor pin source {ref!r}")
        return f"pelagic:editor/{day}"
    if ref.startswith("osm:"):
        kind, _, number = ref[4:].partition("/")
        if kind not in ("node", "way", "relation") or not number.isdigit():
            sys.exit(f"bad OpenStreetMap pin source {ref!r}")
        return f"https://www.openstreetmap.org/{kind}/{number}"
    if ref.startswith("https://"):
        if any(c.isspace() for c in ref): sys.exit(f"bad pin source URL {ref!r}")
        return ref
    if ref.startswith("Q") and ref[1:].isdigit():
        return f"https://www.wikidata.org/wiki/{ref}"
    return "https://en.wikipedia.org/wiki/" + quote(ref.replace(" ", "_"), safe="(),'_")


def check_details(key, d):
    def fail(msg):
        sys.exit(f"details.json {key}: {msg}")
    for k, v in d.items():
        if k not in DETAIL_KEYS: fail(f"unknown key {k}")
        if not isinstance(v, DETAIL_KEYS[k]) or isinstance(v, bool) != (DETAIL_KEYS[k] is bool): fail(f"{k} has the wrong type")
    if not d.get("sources") or not all(str(u).startswith("https://") and not any(c.isspace() for c in str(u)) for u in d["sources"]): fail("needs https sources")
    # Measurements in text are converted to feet/miles/°F in the app, so an
    # article in front of one ("an 80 m wall" -> "an 260 ft wall") can end up wrong.
    texts = [v for v in d.values() if isinstance(v, str)] + [t for v in d.values() if isinstance(v, list) for t in v if isinstance(t, str)]
    texts += [s["note"] for s in d.get("spots", []) if isinstance(s, dict) and isinstance(s.get("note"), str)]
    for t in texts:
        if re.search(r"\b[Aa]n? \d[\d,.]*(?:\s?[–-]\s?\d[\d,.]*)?\s?(?:km²|km|m|°C)(?![^\W\d_])", t):
            fail(f"reword 'a/an' before a measurement: {t[:60]}")
    if not set(d.get("access", [])) <= ACCESS: fail("bad access")
    if d.get("level") and d["level"] not in LEVELS: fail("bad level")
    if not set(d.get("specialties", [])) <= SPECIALTIES: fail("bad specialties")
    if d.get("current") and d["current"] not in CURRENTS: fail("bad current")
    if not all(isinstance(m, int) and 1 <= m <= 12 for m in d.get("bestMonths", [])): fail("bad months")
    for lo, hi in (("depthMinMeters", "depthMaxMeters"), ("waterTempMinC", "waterTempMaxC"), ("visibilityMinMeters", "visibilityMaxMeters")):
        if lo in d and hi in d and d[lo] > d[hi]: fail(f"{lo} is above {hi}")
    for shop in d.get("diveShops", []):
        if not isinstance(shop, dict) or not shop.get("name") or set(shop) - {"name", "url"}: fail("bad dive shop")
    for spot in d.get("spots", []):
        if not isinstance(spot, dict) or not spot.get("name") or set(spot) - {"name", "depthMinMeters", "depthMaxMeters", "note"}: fail("bad spot")
        if spot.get("depthMinMeters", 0) > spot.get("depthMaxMeters", 10**6): fail(f"spot {spot['name']} depths are reversed")


def load_details():
    path = os.path.join(here, "details.json")
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as f:
        details = json.load(f)
    for key, d in details.items():
        check_details(key, d)
    return details


def load_outlines():
    """outlines.json: "CC|Name" -> {"source": "osm:way/123", "rings": [[[lat, lon], ...], ...]}
    and, for a park or protected-area border used as the fallback, "park": its name.
    Outer rings of the OpenStreetMap shape, simplified to about 50 m.
    "keepsPin": true on a drawn outline leaves the site its own pin and pin
    source inside the shape: an exact pin, a region, or a former park border
    (apply-outline-submission.py)."""
    outlines = {}
    # outlines.json comes from OpenStreetMap (fetch-outlines.py, rewritten on
    # each fetch); drawn-outlines.json holds shapes drawn by hand around
    # points Serge gave, sourced "editor:<date>" (e.g. St Johns, 2026-12-13).
    for name in ("outlines.json", "drawn-outlines.json"):
        path = os.path.join(here, name)
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                for key, o in json.load(f).items():
                    if key in outlines: sys.exit(f"{name} {key}: outlined twice")
                    outlines[key] = o
    for key, o in outlines.items():
        def fail(msg):
            sys.exit(f"outlines.json {key}: {msg}")
        if not {"source", "rings"} <= set(o) <= {"source", "rings", "park", "keepsPin"}: fail("needs source and rings, and optionally park or keepsPin")
        if "park" in o and not (isinstance(o["park"], str) and o["park"].strip()): fail("park must be a name")
        if not o["source"].startswith(("osm:", "editor:")): fail("outlines come from OpenStreetMap or are drawn by the team")
        if o["source"].startswith("editor:") and "park" in o: fail("a drawn outline is the site's own shape")
        source_url(o["source"])
        if not o["rings"]: fail("no rings")
        for ring in o["rings"]:
            if len(ring) < 4 or ring[0] != ring[-1]: fail("each ring needs 4+ points and must close")
            if not all(len(p) == 2 and -90 <= p[0] <= 90 and -180 <= p[1] <= 180 for p in ring): fail("bad point")
    return outlines


def load():
    details = load_details()
    outlines = load_outlines()
    with open(os.path.join(here, "towns.json"), encoding="utf-8") as f:
        towns = json.load(f)
    used, used_outlines = set(), set()
    with open(os.path.join(here, "sites.csv"), encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    sites, seen = [], set()
    for n, row in enumerate(rows, start=2):
        def fail(msg):
            sys.exit(f"sites.csv line {n}: {msg}")
        name, country = row["name"].strip(), row["country_code"].strip().upper()
        if not name: fail("name is empty")
        if len(country) != 2 or not country.isalpha(): fail(f"bad country code {country!r}")
        lat, lon = float(row["latitude"]), float(row["longitude"])
        if not (-90 <= lat <= 90 and -180 <= lon <= 180): fail("coordinates out of range")
        if row["pin"] not in PINS: fail(f"pin must be one of {sorted(PINS)}")
        if not row["pin_source"].strip(): fail("pin_source is empty")
        types = [t for t in row["types"].split(";") if t]
        if any(t not in TYPES for t in types) or (row["rank"] and not types): fail(f"bad types {row['types']!r}")
        lists = ["top100"] if row["rank"] else []
        for entry in filter(None, row.get("lists", "").split(";")):
            list_id, _, place = entry.partition(":")
            if list_id not in LIST_BY_ID or list_id == "top100" or not place.isdigit(): fail(f"bad list {entry!r}")
            if list_id in lists: fail(f"list {list_id} twice")
            lists.append(list_id)
        if not lists: fail("the site is in no list")
        lists.sort(key=lambda i: [l["id"] for l in LISTS].index(i))
        photo_search = row.get("photo_search", "").strip()
        sid = site_id(country, name)
        if sid in seen: fail(f"duplicate site {name} ({country})")
        seen.add(sid)
        sites.append({
            "id": sid,
            "name": name,
            "area": row["area"].strip(),
            "state": row["state"].strip(),
            "countryCode": country,
            "latitude": lat,
            "longitude": lon,
            "pin": row["pin"],
            "types": types,
            "sources": [source_url(row["pin_source"].strip())] + [LIST_BY_ID[i]["url"] for i in lists],
            "rank": int(row["rank"]) if row["rank"] else None,
            "lists": lists,
        })
        if photo_search:
            sites[-1]["photoSearch"] = photo_search
        key = f"{country}|{name}"
        town = towns.get(key, {})
        if town.get("city"): sites[-1]["city"] = town["city"]
        sites[-1]["state"] = sites[-1]["state"] or town.get("state", "")
        if "region" in types and key not in outlines: fail("a dive region needs an outline")
        if key in outlines:
            o = outlines[key]
            if row["pin"] == "site" and not o.get("keepsPin"): fail("a site pin needs no outline, unless it keeps its pin")
            pts = [p for ring in o["rings"] for p in ring]
            lats, lons = [p[0] for p in pts], [p[1] for p in pts]
            if "park" in o:
                # A park border is only a fallback: the pin keeps its own
                # rough spot and source, inside the park, and the park's
                # OpenStreetMap object is credited as a further source.
                if not (min(lats) <= lat <= max(lats) and min(lons) <= lon <= max(lons)):
                    fail("pin must lie inside the park outline")
                if source_url(o["source"]) not in sites[-1]["sources"]:
                    sites[-1]["sources"].insert(1, source_url(o["source"]))
            elif o.get("keepsPin"):
                if not (min(lats) <= lat <= max(lats) and min(lons) <= lon <= max(lons)):
                    fail("pin must lie inside the outline")
            else:
                if source_url(row["pin_source"].strip()) != source_url(o["source"]): fail("pin_source must be the outline's source")
                # The pin sits at the centre of the outline's bounding box.
                if abs(lat - (min(lats) + max(lats)) / 2) > 0.0002 or abs(lon - (min(lons) + max(lons)) / 2) > 0.0002:
                    fail("pin must be the centre of the outline")
            sites[-1]["outline"] = o["rings"]
            if "park" in o:
                sites[-1]["outlineArea"] = o["park"]
            used_outlines.add(key)
        if key in details:
            sites[-1]["details"] = details[key]
            used.add(key)
    if set(outlines) - used_outlines:
        sys.exit(f"outlines.json has sites that are not in sites.csv: {sorted(set(outlines) - used_outlines)}")
    unknown = set(details) - used
    if unknown:
        sys.exit(f"details.json has sites that are not in sites.csv: {sorted(unknown)}")
    return sites


def sql_text(value):
    return "null" if value in (None, "") else "'" + str(value).replace("'", "''") + "'"


def site_row(s):
    return "  (" + ", ".join([
        sql_text(s["id"]), sql_text(s["name"]),
        f"'SRID=4326;POINT({s['longitude']} {s['latitude']})'",
        ("'SRID=4326;MULTIPOLYGON(" + ",".join("((" + ",".join(f"{p[1]} {p[0]}" for p in ring) + "))" for ring in s["outline"]) + ")'") if "outline" in s else "null",
        sql_text(s.get("outlineArea")),
        sql_text(s["countryCode"]), sql_text(s["area"]), sql_text(s["state"]), sql_text(s.get("city")),
        sql_text(s["pin"]), "array[" + ", ".join(sql_text(t) for t in s["types"]) + "]::text[]",
        "array[" + ", ".join(sql_text(t) for t in s["lists"]) + "]::text[]",
        sql_text(s.get("photoSearch")),
        (sql_text(json.dumps(s["details"], ensure_ascii=False, sort_keys=True)) + "::jsonb") if "details" in s else "null",
        str(s["details"]["depthMaxMeters"]) if "details" in s and "depthMaxMeters" in s["details"] else "null",
        sql_text(json.dumps(s["sources"])) + "::jsonb", sql_text(CHECKED_ON),
        "'approved'", "null",
    ]) + ")"


COLUMNS = ["id", "name", "location", "outline", "outline_area", "country_code", "region", "state_region", "city", "pin_precision",
           "site_types", "lists", "photo_search", "details", "max_depth_m", "sources", "verified_on", "status", "submitted_by"]


def write_update_sql(sites, bundled, path):
    """Upsert the sites that differ from origin/main's bundled list."""
    rel = "PelagicKit/Sources/PelagicKit/Resources/DiveSites.json"
    try:
        base = json.loads(subprocess.run(["git", "show", f"origin/main:{rel}"], cwd=root, check=True,
                                         capture_output=True, text=True).stdout)["sites"]
    except (subprocess.CalledProcessError, OSError) as e:
        sys.exit(f"needs git and a fetched origin/main to compare against: {e}")
    before = {b["id"]: b for b in base}
    # A site taken off the list is deleted; dives that named it keep their own
    # name and place (dives.site_id is "on delete set null").
    gone = sorted(set(before) - {b["id"] for b in bundled})
    changed = [s for s, b in zip(sites, bundled) if before.get(b["id"]) != b]
    if not changed and not gone:
        print("no site changed since origin/main: no migration written")
        return
    keep = {"id", "status", "submitted_by"}
    lines = [
        "-- Generated by scripts/dive-sites/make-dive-sites.py --migration: dive sites changed since",
        "-- the previous batch (confirmed pins, outlines, details). Do not edit by hand.",
        f"-- {len(changed)} sites: " + ", ".join(s["name"] for s in changed),
    ]
    if gone:
        lines += [
            "-- Removed: " + ", ".join(before[i]["name"] for i in gone),
            "",
            "delete from public.dive_sites where submitted_by is null and id in (" + ", ".join(f"'{i}'" for i in gone) + ");",
        ]
    if changed:
        lines += [
            "",
            "insert into public.dive_sites",
            "  (" + ", ".join(COLUMNS) + ")",
            "values",
            ",\n".join(site_row(s) for s in changed),
            "on conflict (id) do update set",
            "  " + ",\n  ".join(f"{c} = excluded.{c}" for c in COLUMNS if c not in keep) + ";",
        ]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{len(changed)} changed and {len(gone)} removed sites in {os.path.relpath(path, root)}")


def write_sql(sites, path):
    lines = [
        "-- Generated by scripts/dive-sites/make-dive-sites.py from scripts/dive-sites/sites.csv.",
        "-- Do not edit by hand: change the CSV and re-run the script.",
        *[f"-- List: {l['title']}, {l['url']}" for l in LISTS],
        f"-- Pins from OpenStreetMap (© OpenStreetMap contributors, ODbL), Wikipedia or Wikidata coordinates, checked {CHECKED_ON}.",
        "",
        "insert into public.dive_sites",
        "  (id, name, location, outline, outline_area, country_code, region, state_region, pin_precision, site_types, lists, photo_search, details, max_depth_m, sources, verified_on, status, submitted_by)",
        "values",
    ]
    values = []
    for s in sites:
        values.append("  (" + ", ".join([
            sql_text(s["id"]), sql_text(s["name"]),
            f"'SRID=4326;POINT({s['longitude']} {s['latitude']})'",
            ("'SRID=4326;MULTIPOLYGON(" + ",".join("((" + ",".join(f"{p[1]} {p[0]}" for p in ring) + "))" for ring in s["outline"]) + ")'") if "outline" in s else "null",
            sql_text(s.get("outlineArea")),
            sql_text(s["countryCode"]), sql_text(s["area"]), sql_text(s["state"]),
            sql_text(s["pin"]), "array[" + ", ".join(sql_text(t) for t in s["types"]) + "]::text[]",
            "array[" + ", ".join(sql_text(t) for t in s["lists"]) + "]::text[]",
            sql_text(s.get("photoSearch")),
            (sql_text(json.dumps(s["details"], ensure_ascii=False, sort_keys=True)) + "::jsonb") if "details" in s else "null",
            str(s["details"]["depthMaxMeters"]) if "details" in s and "depthMaxMeters" in s["details"] else "null",
            sql_text(json.dumps(s["sources"])) + "::jsonb", sql_text(CHECKED_ON),
            "'approved'", "null",
        ]) + ")")
    lines.append(",\n".join(values))
    lines.append("on conflict (id) do nothing;")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def main():
    sites = load()
    bundled = [{k: v for k, v in s.items() if k != "rank"} for s in sites]
    out = os.path.join(root, "PelagicKit/Sources/PelagicKit/Resources/DiveSites.json")
    with open(out, "w", encoding="utf-8") as f:
        json.dump({"version": 1, "checkedOn": CHECKED_ON, "list": {"title": LIST["title"], "url": LIST["url"]},
                   "lists": LISTS, "sites": bundled},
                  f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    args = sys.argv[1:]
    if args[:1] == ["--migration"] and len(args) == 2 and re.fullmatch(r"\d{14}_[a-z0-9_]+", args[1]):
        path = os.path.join(root, "supabase/migrations", args[1] + ".sql")
        if os.path.exists(path) and subprocess.run(["git", "cat-file", "-e", f"origin/main:{os.path.relpath(path, root)}"],
                                                   cwd=root, capture_output=True).returncode == 0:
            sys.exit(f"{args[1]} is already on main: pick a new timestamp")
        write_update_sql(sites, bundled, path)
    elif args:
        sys.exit("usage: make-dive-sites.py [--migration <yyyymmddhhmmss>_dive_site_updates]")
    print(f"{len(sites)} sites")


if __name__ == "__main__":
    main()
