#!/usr/bin/env python3
"""Fills gaps left by pull-group.py: more photo candidates, missing
Wikipedia descriptions and missing IUCN statuses. Standard library only;
run where the public APIs are reachable.

    python3 scripts/species/pull-extra.py rays
    python3 scripts/species/pull-extra.py rays --more "Myliobatis californica,Raja brachyura"

With --more, only the named species get up to 16 further photo candidates
(older than any already listed, up to 90 observations deep); the rest of
the file is kept.

Reads scripts/species/pulled/<category>.json, writes
scripts/species/pulled/<category>-extra.json:

    {name: {"photos": [[photoID, ext, licence, credit, alive]], "wikipedia": title,
            "extract": text, "iucn": "VU", "iucn_source": url}}

* Photos: for species with fewer than 3 picked candidates, up to 12
  research-grade observations with a CC0 / CC BY / CC BY-SA photo, most
  voted first. Observations annotated as dead are skipped; alive is true
  when annotated alive, else null. Every photo is still checked by hand.
* Descriptions: the Wikipedia summary, trying iNaturalist's Wikipedia link,
  then the scientific name, then the common name.
* IUCN: the status in the Wikipedia article's species box (IUCN 3.1).
"""
import json, os, re, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
UA = {'User-Agent': 'PelagicSpeciesPull/1.0 (dive log species list; build-time script)'}


def get(url, tries=4):
    for t in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
                body = r.read()
                return json.loads(body) if body.strip() else None
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            time.sleep(4 * (t + 1))
        except Exception:
            time.sleep(4 * (t + 1))
    return None


def inat(path, **q):
    time.sleep(1.1)
    return get('https://api.inaturalist.org/v1/' + path + '?' + urllib.parse.urlencode(q)) or {'results': []}


def summary(title):
    s = get('https://en.wikipedia.org/api/rest_v1/page/summary/' + urllib.parse.quote(title.replace(' ', '_'), safe=''))
    if s and s.get('type') == 'standard' and s.get('extract'):
        return s.get('titles', {}).get('canonical'), s['extract']
    return None, None


def iucn(title):
    r = get('https://en.wikipedia.org/w/api.php?action=parse&prop=wikitext&format=json&redirects=1&page=' + urllib.parse.quote(title))
    text = ((r or {}).get('parse') or {}).get('wikitext', {}).get('*', '')
    m = re.search(r'\|\s*status\s*=\s*(LC|NT|VU|EN|CR|DD|EW|EX)\b', text)
    return m.group(1) if m else None


def main():
    cat = sys.argv[1]
    more = set(sys.argv[sys.argv.index('--more') + 1].split(',')) if '--more' in sys.argv else None
    pulled = json.load(open(os.path.join(HERE, 'pulled', cat + '.json')))
    dest = os.path.join(HERE, 'pulled', cat + '-extra.json')
    out = json.load(open(dest)) if more and os.path.exists(dest) else {}
    for name, p in pulled['species'].items():
        if more is not None and name not in more:
            continue
        e = out.get(name, {}) if more else {}
        if more or len(p.get('photos') or []) < 3:
            results = []
            for page in ((1, 2, 3) if more else (1,)):
                results += inat('observations', taxon_id=p['inat'], quality_grade='research', photo_license='cc0,cc-by,cc-by-sa',
                                order_by='votes', per_page=30, page=page)['results']
            picked = {str(x[0]) for x in (p.get('photos') or []) + (e.get('photos') or [])}
            photos = list(e.get('photos') or []) if more else []
            limit = len(photos) + 16 if more else 12
            for o in results:
                ann = {(a.get('controlled_attribute_id'), a.get('controlled_value_id')) for a in o.get('annotations') or []}
                if (17, 19) in ann:
                    continue  # dead
                alive = True if (17, 18) in ann else None
                for ph in o.get('photos') or []:
                    if ph.get('license_code') not in ('cc0', 'cc-by', 'cc-by-sa'):
                        continue
                    m = re.search(r'photos/(\d+)/square\.(\w+)', ph.get('url') or '')
                    if m and m.group(1) not in picked:
                        photos.append([m.group(1), m.group(2), ph['license_code'], o['user'].get('name') or o['user']['login'], alive])
                        break
                if len(photos) >= limit:
                    break
            e['photos'] = photos
        if more:
            out[name] = e
            print(name, len(e['photos']), flush=True)
            continue
        if not p.get('extract'):
            tries = [urllib.parse.unquote(p['wikipedia_url'].split('/wiki/')[1])] if p.get('wikipedia_url') else []
            tries += [p.get('valid') or name, name, p.get('common') or '']
            for t in [x for x in tries if x]:
                title, text = summary(t)
                if text:
                    e['wikipedia'], e['extract'] = title, text
                    break
        if not p.get('iucn'):
            title = e.get('wikipedia') or p.get('wikipedia') or (p.get('valid') or name)
            status = iucn(title)
            if status:
                e['iucn'] = status
                e['iucn_source'] = 'https://en.wikipedia.org/wiki/' + urllib.parse.quote(title.replace(' ', '_'))
        if e:
            out[name] = e
        print(name, {k: (len(v) if isinstance(v, list) else bool(v)) for k, v in e.items()}, flush=True)
    json.dump(out, open(dest, 'w'), ensure_ascii=False, indent=0, sort_keys=True)
    print('wrote', dest, len(out))


if __name__ == '__main__':
    main()
