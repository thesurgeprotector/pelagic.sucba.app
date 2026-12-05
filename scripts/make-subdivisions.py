# Regenerates PelagicKit/Sources/PelagicKit/Resources/Subdivisions.json from Unicode CLDR.
# Download common/subdivisions/en.xml and common/supplemental/subdivisions.xml from
# github.com/unicode-org/cldr into /tmp, then run:
#   python3 scripts/make-subdivisions.py PelagicKit/Sources/PelagicKit/Resources/Subdivisions.json
# Data: Unicode CLDR, Unicode License v3 (see Resources/CLDR-LICENSE.txt).
import re, json, sys
sub = open('/tmp/subdivisions.xml', encoding='utf-8').read()
en = open('/tmp/en.xml', encoding='utf-8').read()
names = dict(re.findall(r'<subdivision type="([a-z0-9]+)"[^>]*>([^<]+)</subdivision>', en))
import html
out = {}
for country, contains in re.findall(r'<subgroup type="([A-Z]{2})" contains="([^"]+)"', sub):
    items = []
    for code in contains.split():
        n = names.get(code)
        if not n: continue
        iso = country + '-' + code[2:].upper()
        items.append([iso, html.unescape(n)])
    if items:
        items.sort(key=lambda x: x[1].casefold())
        out[country] = items
json.dump(out, open(sys.argv[1], 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'), sort_keys=True)
print(len(out), sum(len(v) for v in out.values()))
