#!/usr/bin/env python3
"""Pulls one species group (e.g. sharks) for every registry dive site.

Runs on a machine that can reach the public APIs (the build containers
can't): Python 3 standard library only.

    python3 scripts/species/pull-group.py sharks 551307 368408

Arguments: the category id, the group's iNaturalist taxon id and its WoRMS
AphiaID (sharks: Selachii, 551307 / 368408). Writes
scripts/species/pulled/<category>.json:

    {"species": {name: profile}, "sites": {"lat,lon": {"i": ..., "o": ...}}}

* Species: every species of the group with at least MIN_OBS verifiable
  iNaturalist observations within 20 km of the dive sites, with WoRMS name,
  authority, order and family, Wikidata id and IUCN status, the Wikipedia
  summary, an OBIS grid (cell + 0-9 level) and up to 8 candidate photos
  (alive, CC0 / CC BY / CC BY-SA). Photos are picked by hand afterwards.
* Sites: per site, i[name] = [research-grade by month, other verifiable by
  month] from iNaturalist, o[name] = survey records by month from OBIS
  (iNaturalist's copy left out), within 20 km.

Progress is cached in /tmp/pelagic-pull-<category>.json, so a rerun picks
up where it stopped. iNaturalist asks for about one request a second.
"""
import json, math, os, re, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
SITES = os.path.join(ROOT, 'PelagicKit/Sources/PelagicKit/Resources/DiveSites.json')
MIN_OBS = 2
RADIUS_KM = 20
# iNaturalist names WoRMS doesn't know yet, looked up under WoRMS's name.
WORMS_NAMES = {
    'Aethalodelphis obliquidens': 'Lagenorhynchus obliquidens',  # Pacific white-sided dolphin
    'Aethalodelphis obscurus': 'Lagenorhynchus obscurus',  # dusky dolphin
}
UA = {'User-Agent': 'PelagicSpeciesPull/1.0 (dive log species list; build-time script)'}
B32 = '0123456789bcdefghjkmnpqrstuvwxyz'


def get(url, tries=5):
    for t in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120) as r:
                body = r.read()
                # WoRMS answers 204 with no body when a name is unknown.
                if r.status == 204 or not body.strip():
                    return None
                return json.loads(body)
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            if e.code == 429:
                # Rate limited: pause for hours rather than keep knocking (Serge, 2026-12-15).
                # PELAGIC_429_PAUSE sets the pause in seconds (default 3 hours).
                pause = int(os.environ.get('PELAGIC_429_PAUSE', 3 * 3600))
                print(time.strftime('%H:%M'), '429 from', url.split('?')[0][:80],
                      '- pausing', pause // 60, 'min', flush=True)
                time.sleep(pause)
                continue
            time.sleep(5 * (t + 1))
        except Exception:
            time.sleep(5 * (t + 1))
    raise RuntimeError('failed: ' + url[:100])


def inat(path, **q):
    time.sleep(1.5)
    return get('https://api.inaturalist.org/v1/' + path + '?' + urllib.parse.urlencode(q), tries=4)


def geohash(lat, lon, p):
    la, lo, h, even, bit, ch = [-90.0, 90.0], [-180.0, 180.0], '', True, 0, 0
    while len(h) < p:
        r, v = (lo, lon) if even else (la, lat)
        m = (r[0] + r[1]) / 2
        if v >= m:
            ch, r[0] = ch * 2 + 1, m
        else:
            ch, r[1] = ch * 2, m
        even = not even
        bit += 1
        if bit == 5:
            h, bit, ch = h + B32[ch], 0, 0
    return h


def obis_grid_one(aphia, p):
    """Cells for one AphiaID, or None when OBIS doesn't know the id."""
    url = f'https://api.obis.org/v3/occurrence/grid/{p}?taxonid={aphia}'
    g = get(url) or {'features': []}
    for wait in (5, 30):  # OBIS sometimes answers without its features list; ask again
        if 'features' in g or g.get('error') == 'NAME_NOT_FOUND': break
        time.sleep(wait); g = get(url) or {'features': []}
    if g.get('error') == 'NAME_NOT_FOUND': return None
    if 'features' not in g: raise RuntimeError(f'OBIS grid for {aphia} came back without features: {str(g)[:200]}')
    out = []
    for f in g['features']:
        c = f['geometry']['coordinates'][0]
        out.append((geohash(sum(x[1] for x in c) / len(c), sum(x[0] for x in c) / len(c), p), f['properties']['n']))
    return out


def obis_grid(aphias, p):
    """Cells for the first of the ids (accepted, then synonyms) OBIS has
    records under. A newly renamed species can be unknown to OBIS under its
    new id while its records sit under an older name. Returns (cells, id)."""
    for aphia in aphias:
        cells = obis_grid_one(aphia, p)
        if cells: return cells, aphia
    return [], None


def synonyms(aphia):
    """WoRMS synonyms: [(AphiaID, scientificname)]."""
    rows = get(f'https://www.marinespecies.org/rest/AphiaSynonymsByAphiaID/{aphia}?offset=1') or []
    return [(r['AphiaID'], r['scientificname']) for r in rows if r.get('AphiaID')]


def grid_levels(cells):
    mx = max([2] + [n for _, n in cells])
    return [(h, round(9 * math.log(n) / math.log(mx))) for h, n in cells]


def circle(lat, lon, km):
    pts = []
    for i in range(25):
        b, d = i / 24 * 2 * math.pi, km / 6371
        la1, lo1 = math.radians(lat), math.radians(lon)
        la2 = math.asin(math.sin(la1) * math.cos(d) + math.cos(la1) * math.sin(d) * math.cos(b))
        lo2 = lo1 + math.atan2(math.sin(b) * math.sin(d) * math.cos(la1), math.cos(d) - math.sin(la1) * math.sin(la2))
        pts.append(f'{math.degrees(lo2):.3f} {math.degrees(la2):.3f}')
    return 'POLYGON((' + ','.join(pts) + '))'


def main():
    cat, group_inat, group_obis = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    cache_path = f'/tmp/pelagic-pull-{cat}.json'
    C = json.load(open(cache_path)) if os.path.exists(cache_path) else {'counts': {}, 'species': {}, 'sites': {}}
    save = lambda: json.dump(C, open(cache_path, 'w'))
    sites = json.load(open(SITES))['sites']
    keys = list(dict.fromkeys(f"{round(s['latitude'], 3)},{round(s['longitude'], 3)}" for s in sites))
    # Plus the hand-made areas in source.json (e.g. Catalina), so they get every group too.
    for a in json.load(open(os.path.join(HERE, 'source.json')))['areas']:
        keys.append(f"{round(a['center'][0], 3)},{round(a['center'][1], 3)}")
    keys = list(dict.fromkeys(keys))

    # 1. Which species are seen near the sites.
    for i, k in enumerate(keys):
        if k in C['counts']: continue
        lat, lon = k.split(',')
        r = inat('observations/species_counts', taxon_id=group_inat, lat=lat, lng=lon, radius=RADIUS_KM, verifiable='true', per_page=200)
        C['counts'][k] = [[x['taxon']['id'], x['taxon']['name'], x['taxon'].get('preferred_common_name'), x['count']]
                          for x in r['results'] if x['taxon']['rank'] == 'species']
        save(); print('counts', i + 1, len(keys), flush=True)
    total = {}
    for rows in C['counts'].values():
        for tid, name, common, n in rows:
            t = total.setdefault(name, {'inat': tid, 'common': common, 'sites': 0, 'obs': 0})
            t['sites'] += 1; t['obs'] += n
    names = sorted((n for n, t in total.items() if t['obs'] >= MIN_OBS), key=lambda n: (-total[n]['sites'], n))
    print(len(names), 'species', flush=True)

    # 2. Profiles.
    for j, name in enumerate(names):
        if name in C['species'] and (C['species'][name].get('aphia') or name not in WORMS_NAMES): continue
        t = total[name]
        p = {'inat': t['inat'], 'common': t['common'], 'sites': t['sites'], 'obs': t['obs']}
        w = get('https://www.marinespecies.org/rest/AphiaRecordsByName/' + urllib.parse.quote(WORMS_NAMES.get(name, name)) + '?like=false&marine_only=true') or []
        a = next((x for x in w if x['status'] == 'accepted'), w[0] if w else None)
        if a:
            p.update(aphia=a['AphiaID'] if a['status'] == 'accepted' else a['valid_AphiaID'], valid=a['valid_name'],
                     authority=a.get('valid_authority') or a.get('authority'), family=a.get('family'), order=a.get('order'), status=a['status'])
        if not a:
            print('no WoRMS record, skipped:', name, flush=True)
        tx = inat('taxa/' + str(t['inat']))['results'][0]
        p['wikipedia_url'] = tx.get('wikipedia_url')
        b = []
        for taxon in dict.fromkeys([name, WORMS_NAMES.get(name, name)]):
            q = f'SELECT ?i ?s WHERE {{?i wdt:P225 "{taxon}". OPTIONAL{{?i wdt:P141 ?st. ?st rdfs:label ?s FILTER(lang(?s)="en")}}}}'
            wd = get('https://query.wikidata.org/sparql?format=json&query=' + urllib.parse.quote(q))
            b = (wd or {}).get('results', {}).get('bindings', [])
            if b: break
        if b:
            p['wikidata'] = b[0]['i']['value'].rsplit('/', 1)[-1]
            p['iucn'] = b[0].get('s', {}).get('value')
        title = urllib.parse.unquote(p['wikipedia_url'].split('/wiki/')[1]) if p.get('wikipedia_url') else name.replace(' ', '_')
        s = get('https://en.wikipedia.org/api/rest_v1/page/summary/' + urllib.parse.quote(title, safe=''))
        if s:
            p['wikipedia'] = s.get('titles', {}).get('canonical'); p['extract'] = s.get('extract')
        if p.get('aphia'):
            syn = synonyms(p['aphia'])
            p['synonyms'] = [n for _, n in syn]
            ids = [p['aphia']] + [i for i, _ in syn]
            cells, used = obis_grid(ids, 2)
            p['obis_aphia'] = used
            strong = [c for c in grid_levels(cells) if c[1] >= 2]
            p['precision'] = 2
            if 0 < len(strong) <= 12 and used:
                cells, _ = obis_grid([used], 3); p['precision'] = 3
            p['grid'] = ' '.join(h + str(l) for h, l in grid_levels(cells))
        r = inat('observations', taxon_id=t['inat'], quality_grade='research', photo_license='cc0,cc-by,cc-by-sa',
                 term_id=17, term_value_id=18, order_by='votes', per_page=8)
        p['photos'] = []
        for o in r['results']:
            # The filter matches observations with at least one free photo,
            # not only the first one: take the first photo that is free.
            ph = next((x for x in o['photos'] if x.get('license_code') in ('cc0', 'cc-by', 'cc-by-sa')), None)
            if not ph:
                continue
            m = re.search(r'photos/(\d+)/square\.(\w+)', ph['url'])
            if m: p['photos'].append([m.group(1), m.group(2), ph.get('license_code'), o['user'].get('name') or o['user']['login']])
        C['species'][name] = p
        save(); print('profile', j + 1, len(names), name, flush=True)

    # 3. Reports by month at each site.
    want = set(names)
    by_valid = {}
    for n in names:  # OBIS may file records under an older name
        for alias in C['species'][n].get('synonyms', []):
            by_valid.setdefault(' '.join(alias.split()[:2]), n)
    by_valid.update({C['species'][n].get('valid') or n: n for n in names})
    ids = {C['species'][n]['inat']: n for n in names}
    for i, k in enumerate(keys):
        if k in C['sites']: continue
        lat, lon = k.split(',')
        out = {'i': {}, 'o': {}}
        here = [(tid, name) for tid, name, _, _ in C['counts'].get(k, []) if name in want]
        if len(here) > 12:
            # Many species here: 24 species-count calls (12 months x research /
            # all verifiable) cost fewer requests than 2 histograms each.
            h = {name: [[0] * 12, [0] * 12] for _, name in here}
            names_here = {tid: name for tid, name in here}
            for mi in range(12):
                for qi, q in enumerate(({'quality_grade': 'research'}, {'verifiable': 'true'})):
                    page = 1
                    while True:
                        r = inat('observations/species_counts', taxon_id=group_inat, lat=lat, lng=lon, radius=RADIUS_KM,
                                 month=mi + 1, per_page=500, page=page, **q)
                        for x in r['results']:
                            nm = names_here.get(x['taxon']['id'])
                            if nm: h[nm][qi][mi] = x['count']
                        if page * 500 >= r.get('total_results', 0): break
                        page += 1
            for name, (rg, allv) in h.items():
                out['i'][name] = [rg, [max(0, b - a) for a, b in zip(rg, allv)]]
        else:
            for tid, name in here:
                h = []
                for q in ({'quality_grade': 'research'}, {'verifiable': 'true'}):
                    r = inat('observations/histogram', taxon_id=tid, lat=lat, lng=lon, radius=RADIUS_KM, interval='month_of_year', date_field='observed', **q)
                    h.append([r['results']['month_of_year'].get(str(m), 0) for m in range(1, 13)])
                out['i'][name] = [h[0], [max(0, b - a) for a, b in zip(*h)]]
        geo = urllib.parse.quote(circle(float(lat), float(lon), RADIUS_KM))
        ob = get(f'https://api.obis.org/v3/occurrence?taxonid={group_obis}&geometry={geo}&size=10000&fields=scientificName,month,eventDate,datasetName') or {}
        if ob.get('total', 0) > 10000: out['cap'] = ob['total']
        for r in ob.get('results', []):
            if re.search('inaturalist', r.get('datasetName') or '', re.I): continue
            nm = ' '.join((r.get('scientificName') or '').split()[:2])
            nm = by_valid.get(nm, nm)
            if nm not in want: continue
            m = int(r['month']) if str(r.get('month') or '').isdigit() else 0
            if not m:
                mm = re.match(r'^\d{4}-(\d{2})', str(r.get('eventDate') or ''))
                m = int(mm.group(1)) if mm else 0
            if not 1 <= m <= 12: continue
            out['o'].setdefault(nm, [0] * 12)[m - 1] += 1
        C['sites'][k] = out
        save(); print('site', i + 1, len(keys), flush=True)

    os.makedirs(os.path.join(HERE, 'pulled'), exist_ok=True)
    dest = os.path.join(HERE, 'pulled', cat + '.json')
    json.dump({'pulled': time.strftime('%Y-%m-%d'), 'species': {n: C['species'][n] for n in names},
               'sites': {k: v for k, v in C['sites'].items() if v['i'] or v['o']}},
              open(dest, 'w'), ensure_ascii=False, indent=0, sort_keys=True)
    print('wrote', dest)


if __name__ == '__main__':
    main()
