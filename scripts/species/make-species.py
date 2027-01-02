#!/usr/bin/env python3
"""Build the bundled species database (PelagicKit Resources/Species.json).

Input: scripts/species/source.json, the data pulled for each species and
area (see docs/species.md for where each field comes from and its licence).
Output: PelagicKit/Sources/PelagicKit/Resources/Species.json.

Range maps are drawn here, not on the phone: each species' OBIS record grid
(geohash cells, with a 0-9 level that grows with the record count) is
smoothed, cut into three shaded levels (rare, seen, common), stray far-away
clusters are dropped, and land is cut out. Needs numpy, scipy,
scikit-image and shapely (a scratch venv is fine; the app doesn't use them)
and Natural Earth's land polygons (public domain), downloaded once:

    python3 -m venv /tmp/venv && /tmp/venv/bin/pip install numpy scipy scikit-image shapely
    /tmp/venv/bin/python scripts/species/make-species.py
"""
import json, os, sys, urllib.request
import numpy as np
from scipy.ndimage import gaussian_filter, label
from skimage import measure
from shapely.geometry import shape, Polygon, MultiPolygon, box
from shapely.ops import unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, 'PelagicKit/Sources/PelagicKit/Resources/Species.json')
CACHE = os.environ.get('NE_CACHE', '/tmp/natural-earth')
NE = 'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/'

# Diver-friendly groups, each backed by scientific groups (Serge, 2026-12-12).
# Order is the order the app shows them in. `taxa` is for the data pipeline.
CATEGORIES = [
    ('sharks', 'Sharks', 'fish.fill', ['Selachii']),
    ('rays', 'Rays & Skates', 'water.waves', ['Batoidea']),
    ('fish', 'Fish', 'fish', ['Actinopterygii']),
    ('eels', 'Eels', 'SpeciesEel', ['Anguilliformes']),
    ('cephalopods', 'Octopus, Squid & Cuttlefish', 'SpeciesOctopus', ['Cephalopoda']),
    ('nudibranchs', 'Nudibranchs & Sea Slugs', 'SpeciesNudibranch', ['Nudibranchia', 'Heterobranchia']),
    ('mollusks', 'Mollusks', 'SpeciesShell', ['Gastropoda', 'Bivalvia', 'Polyplacophora']),
    ('crustaceans', 'Crabs, Lobsters & Shrimp', 'SpeciesCrab', ['Decapoda']),
    ('echinoderms', 'Sea Stars, Urchins & Cucumbers', 'SpeciesStar', ['Echinodermata']),
    ('corals', 'Corals & Anemones', 'SpeciesCoral', ['Anthozoa']),
    ('jellies', 'Jellyfish', 'SpeciesJellyfish', ['Medusozoa']),
    ('sponges', 'Sponges', 'SpeciesSponge', ['Porifera']),
    ('turtles', 'Sea Turtles', 'tortoise.fill', ['Chelonioidea']),
    ('mammals', 'Marine Mammals', 'pawprint.fill', ['Cetacea', 'Pinnipedia', 'Sirenia']),
    ('algae', 'Kelp, Seaweed & Seagrass', 'SpeciesKelp', ['Phaeophyceae', 'Rhodophyta', 'Chlorophyta', 'Zosteraceae']),
    ('other', 'Other', 'questionmark.circle', []),
]
LICENSES = {
    'pd': ('Public domain', 'https://creativecommons.org/publicdomain/mark/1.0/'),
    'cc0': ('CC0', 'https://creativecommons.org/publicdomain/zero/1.0/'),
    'cc-by': ('CC BY 4.0', 'https://creativecommons.org/licenses/by/4.0/'),
    'cc-by-sa': ('CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
}

B32 = '0123456789bcdefghjkmnpqrstuvwxyz'
def gh_box(h):
    lat = [-90.0, 90.0]; lon = [-180.0, 180.0]; even = True
    for ch in h:
        v = B32.index(ch)
        for b in range(4, -1, -1):
            r = lon if even else lat; m = (r[0] + r[1]) / 2
            if (v >> b) & 1: r[0] = m
            else: r[1] = m
            even = not even
    return lon[0], lat[0], lon[1], lat[1]

def land():
    os.makedirs(CACHE, exist_ok=True)
    geoms = []
    for name in ['ne_10m_land.geojson', 'ne_10m_minor_islands.geojson']:
        path = os.path.join(CACHE, name)
        if not os.path.exists(path):
            urllib.request.urlretrieve(NE + name, path)
        for f in json.load(open(path))['features']:
            geoms.append(shape(f['geometry']).buffer(0))
    return unary_union(geoms)

def ranges(grid, LAND):
    """Shaded range areas from an OBIS geohash grid."""
    cells = [(gh_box(c['cell']), c['level']) for c in grid]
    # Frame from well-recorded cells only, so a stray record far away doesn't
    # turn a coastal species into an ocean-wide map.
    strong = [bx for bx, lv in cells if lv >= 2] or [bx for bx, lv in cells if lv >= 1] or [bx for bx, _ in cells]
    w = max(b[2] for b in strong) - min(b[0] for b in strong)
    h = max(b[3] for b in strong) - min(b[1] for b in strong)
    wide = w > 60 or h > 50 or min(len(c['cell']) for c in grid) <= 2
    if wide:
        res, sigma, simp, X0, X1, Y0, Y1 = 0.25, 3.5, 0.5, -180, 180, -80, 80
    else:
        res, sigma, simp = 0.05, 0.5, 0.04
        X0 = max(-180, min(b[0] for b in strong) - 8); X1 = min(180, max(b[2] for b in strong) + 8)
        Y0 = max(-80, min(b[1] for b in strong) - 8); Y1 = min(80, max(b[3] for b in strong) + 8)
    nx, ny = int((X1 - X0) / res) + 1, int((Y1 - Y0) / res) + 1
    A = np.zeros((ny, nx))
    for (a, b, c, d), lv in cells:
        if c < X0 or a > X1 or d < Y0 or b > Y1: continue
        i0, i1 = max(0, int((b - Y0) / res)), min(ny - 1, int((d - Y0) / res))
        j0, j1 = max(0, int((a - X0) / res)), min(nx - 1, int((c - X0) / res))
        A[i0:i1 + 1, j0:j1 + 1] = np.maximum(A[i0:i1 + 1, j0:j1 + 1], lv + 1)
    raw = A.copy()
    # Ocean-wide maps wrap at the date line, so smoothing carries across it.
    A = gaussian_filter(A, sigma=sigma / res, mode=('nearest', 'wrap') if wide else 'reflect'); A /= A.max()
    labels, n = label(A >= 0.06)
    if wide and n:  # an area crossing the date line is one area, not two
        parent = list(range(n + 1))
        def find(k):
            while parent[k] != k: k = parent[k]
            return k
        for a, b in zip(labels[:, 0], labels[:, -1]):
            if a and b: parent[find(a)] = find(b)
        labels = np.vectorize(find)(labels)
    weight = [raw[labels == k].sum() for k in range(1, n + 1)]  # merged-away ids weigh 0
    # Drop faint strays, but keep any area with well-recorded cells (level 2+),
    # so isolated island populations (Hawaii, Tahiti) stay on the map.
    strong_ids = set(np.unique(labels[raw >= 3]).tolist()) - {0}
    keep = [k + 1 for k, v in enumerate(weight) if v >= 0.1 * max(weight) or (k + 1) in strong_ids]
    A = A * np.isin(labels, keep)
    coast = LAND.intersection(box(X0, Y0, X1, Y1))
    if wide:  # ocean-wide maps: coarse coastline, no small islands
        coast = unary_union([p.simplify(0.25) for p in getattr(coast, 'geoms', [coast]) if p.area > 0.5])
    sea = box(X0, Y0, X1, Y1).difference(coast)
    out = {}
    for name, level in [('rare', 0.06), ('seen', 0.2), ('common', 0.5)]:
        polys = []
        for ctr in measure.find_contours(np.pad(A, 1), level):
            pts = [(X0 + (p[1] - 1) * res, Y0 + (p[0] - 1) * res) for p in ctr]
            if len(pts) > 3:
                pg = Polygon(pts).buffer(0)
                if pg.area > (0.5 if wide else 0.01): polys.append(pg)
        if not polys: continue
        u = polys[0]
        for p in polys[1:]: u = u.symmetric_difference(p)
        u = u.intersection(sea).simplify(simp)
        parts = [p for p in getattr(u, 'geoms', [u]) if isinstance(p, Polygon) and p.area > (0.3 if wide else 0.003)]
        rnd = lambda ring: [[round(y, 2), round(x, 2)] for x, y in ring.coords]
        min_hole = 0.5 if wide else 0.002
        out[name] = [{'outer': rnd(p.exterior), 'holes': [rnd(r) for r in p.interiors if Polygon(r).area > min_hole]} for p in parts]
    return out

SITES = os.path.join(HERE, '..', '..', 'PelagicKit', 'Sources', 'PelagicKit', 'Resources', 'DiveSites.json')
SITE_REPORTS = os.path.join(HERE, 'site-reports')

def load_pulls():
    pulls = {}
    for f in sorted(os.listdir(SITE_REPORTS)) if os.path.isdir(SITE_REPORTS) else []:
        if f.endswith('.json'):
            pulls[f[:-5]] = json.load(open(os.path.join(SITE_REPORTS, f)))
    return pulls

# Species id -> its category, set in main(). A pull can report species
# that belong to another group (the fish pull covers every ray-finned fish,
# eels included): each row goes under its species' own category, and the
# species' own pull wins when both report it.
CATEGORY_OF = {}

def reports_at(pulls, by_name, lat, lon):
    """Category -> report rows for the pulled place at lat, lon."""
    key = f"{round(lat, 3)},{round(lon, 3)}"
    cats = {}
    for cat, pull in pulls.items():
        r = pull.get(key)
        if not r: continue
        for n in sorted(set(r.get('i', {})) | set(r.get('o', {}))):
            conf, unconf = r.get('i', {}).get(n, [[0] * 12, [0] * 12])
            survey = r.get('o', {}).get(n, [0] * 12)
            if sum(conf) + sum(unconf) + sum(survey) == 0 or n not in by_name: continue
            own = CATEGORY_OF.get(by_name[n], cat)
            if own != cat and n in pulls.get(own, {}).get(key, {}).get('i', {}) | pulls.get(own, {}).get(key, {}).get('o', {}):
                continue
            cats.setdefault(own, []).append({'species': by_name[n], 'sightings': conf, 'unconfirmed': unconf, 'survey': survey})
    return cats

def site_areas(by_name):
    """One reports area per registry dive site (id = the site's id, 20 km),
    from site-reports/<category>.json, which pull-site-reports.js writes:
    {"<lat>,<lon>": {"i": {name: [confirmed[12], unconfirmed[12]]},
                     "o": {name: survey[12]}}}. Sites with no reports are
    left out; the app falls back to ranges there."""
    sites = json.load(open(SITES))['sites']
    pulls = load_pulls()
    out = []
    for site in sites:
        cats = reports_at(pulls, by_name, site['latitude'], site['longitude'])
        if cats:
            out.append({'id': site['id'], 'name': site['name'],
                        'center': {'latitude': site['latitude'], 'longitude': site['longitude']},
                        'radiusKm': 20, 'keywords': [], 'countryCode': site.get('countryCode'), 'categories': cats})
    print(len(out), 'dive site areas')
    return out

def main():
    src = json.load(open(os.path.join(HERE, 'source.json')))
    LAND = land()
    species = []
    for s in src['species']:
        sid = f"worms:{s['aphiaID']}"
        photos = [{
            'url': p['url'], 'credit': p['credit'] or None,
            'license': LICENSES[p['license']][0], 'licenseURL': LICENSES[p['license']][1],
            'sourceURL': f"https://www.inaturalist.org/photos/{p['inaturalistPhotoID']}",
        } for p in s['photos']]
        species.append({
            'id': sid, 'scientificName': s['scientificName'], 'authority': s['authority'],
            'commonName': s['commonName'], 'otherNames': s['otherNames'], 'category': s['category'],
            'order': s['order'], 'family': s['family'], 'aphiaID': s['aphiaID'],
            'inaturalistTaxonID': s['inaturalistTaxonID'], 'wikidata': s['wikidata'], 'iucn': s['iucn'],
            'description': s['description'], 'descriptionURL': f"https://en.wikipedia.org/wiki/{s['wikipedia']}" if s.get('wikipedia') else None,
            'photos': photos, 'needsPhoto': s['needsPhoto'], 'range': ranges(s['grid'], LAND),
        })
        print(sid, s['commonName'], {k: len(v) for k, v in species[-1]['range'].items()})
        # Every species needs a range on land-clipped water; one whose
        # reports all fall inland (freshwater) has none, so it is left out.
        if not any(species[-1]['range'].values()):
            print('skip, no sea range:', s['scientificName'])
            species.pop()
    by_name = {s['scientificName']: s['id'] for s in species}
    CATEGORY_OF.update({s['id']: s['category'] for s in species})
    areas = []
    for a in src['areas']:
        cats = {}
        for cat, rows in a['categories'].items():
            cats[cat] = [{'species': by_name[r['species']], 'sightings': r['sightings'],
                          'unconfirmed': r['unconfirmed'], 'survey': r['survey']} for r in rows]
        # Groups pulled later (pull-group.py includes these centres) fill in
        # categories the hand-made area doesn't have yet.
        for cat, rows in reports_at(load_pulls(), by_name, a['center'][0], a['center'][1]).items():
            cats.setdefault(cat, rows)
        areas.append({'id': a['id'], 'name': a['name'], 'center': {'latitude': a['center'][0], 'longitude': a['center'][1]},
                      'radiusKm': a['radiusKm'], 'keywords': a['keywords'], 'countryCode': a['countryCode'], 'categories': cats})
    areas += site_areas(by_name)
    db = {'version': 1, 'pulled': src['pulled'],
          'categories': [{'id': i, 'name': n, 'systemImage': img, 'taxa': t} for i, n, img, t in CATEGORIES],
          'species': species, 'areas': areas}
    write_split(db)


# GitHub refuses files over 100 MB, so the species go in parts of at most
# PART_BYTES each: Species-<category>.json, or Species-<category>-<n>.json
# when one category is bigger. Species.json lists them in load order.
PART_BYTES = 40_000_000


def write_split(db):
    folder = os.path.dirname(OUT)
    for name in os.listdir(folder):
        if name.startswith('Species-') and name.endswith('.json'):
            os.remove(os.path.join(folder, name))
    parts, chunks = [], {}
    for s in db['species']:
        chunks.setdefault(s['category'], []).append(s)
    for cat in [c[0] for c in CATEGORIES] + sorted(set(chunks) - {c[0] for c in CATEGORIES}):
        rows = chunks.get(cat, [])
        groups, size = [[]], 0
        for s in rows:
            n = len(json.dumps(s, ensure_ascii=False, separators=(',', ':')).encode())
            if groups[-1] and size + n > PART_BYTES:
                groups.append([]); size = 0
            groups[-1].append(s); size += n
        for i, group in enumerate(g for g in groups if g):
            name = f'Species-{cat}' if len(groups) == 1 else f'Species-{cat}-{i + 1}'
            path = os.path.join(folder, name + '.json')
            with open(path, 'w') as f:
                json.dump({'species': group}, f, ensure_ascii=False, separators=(',', ':'))
            parts.append(name)
            print('wrote', path, os.path.getsize(path), 'bytes')
    main_db = dict(db, species=[], parts=parts)
    with open(OUT, 'w') as f:
        json.dump(main_db, f, ensure_ascii=False, separators=(',', ':'))
    print('wrote', OUT, os.path.getsize(OUT), 'bytes')

if __name__ == '__main__':
    if sys.argv[1:] == ['--split']:
        db = json.load(open(OUT))
        assert db['species'], 'Species.json is already split'
        write_split(db)
    else:
        main()
