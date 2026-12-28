# Finds the nearest town, and the state where sites.csv has none, for each
# site in sites.csv. Writes towns.json, which make-dive-sites.py puts in the
# registry, so choosing a site fills in its city with no signal.
#
# Towns come from GeoNames (geonames.org, CC BY 4.0, credited in the app), as
# packaged in the npm module "cities.json":
#   curl -s https://registry.npmjs.org/cities.json/-/cities.json-1.1.67.tgz | tar xz -C <empty folder>
#   python3 -I scripts/dive-sites/nearest-towns.py <that folder>/package
#
# Rules: the nearest town in the same country, no further than 70 km; none
# otherwise (atolls, open sea). TOWN_FIXES corrects picks checked by hand:
# a neighbourhood instead of the town, or a town on another island. Each fix
# must itself be in GeoNames. "" means no town.
import csv, json, math, os, sys, unicodedata

LIMIT_KM = 70
TOWN_FIXES = {
    "FM|San Francisco Maru": "Weno", "FM|Fujikawa Maru": "Weno",
    "PW|Ulong Channel": "Koror", "PW|Chandelier Cave": "Koror",
    "MY|Barracuda Point": "Semporna", "MY|South Point": "Semporna", "MY|Sipadan Drop Off": "Semporna",
    "MV|Kakani": "Eydhafushi", "KY|USS Kittiwake": "West Bay", "KY|Shark Alley": "East End",
    "KY|MV Captain Keith Tibbetts": "", "KY|Stingray City": "", "VI|Cane Bay Wall": "Christiansted",
    "TC|Gorgonia Wall": "Providenciales", "US|Blue Heron Bridge": "Riviera Beach", "US|M/V Castor": "Boynton Beach",
    "TH|Richelieu Rock": "Khura Buri", "MZ|Neptune's Arm": "Mocímboa da Praia",
    "BQ|Hilma Hooker": "Kralendijk", "BQ|Margate Bay": "Kralendijk", "BQ|Salt Pier": "Kralendijk", "BQ|Bonaire National Marine Park": "Kralendijk",
    "CW|Tugboat": "Willemstad", "HN|Great Wall": "", "JP|Kuba Island": "", "PT|Baixa do Ambrósio": "", "CU|Jardines de la Reina": "",
    # Pins that stand for a whole region or country.
    "BZ|Winter Wonderland": "", "PR|Puerto Rico": "", "DM|Sperm Whales": "", "EC|Galápagos Islands": "", "ID|Raja Ampat": "",
}
# Where GeoNames spells the state differently from the app's list (CLDR), or
# the nearest town is in another one.
STATE_FIXES = {
    "BZ|Great Blue Hole": "Belize", "BZ|Half Moon Wall": "Belize", "IS|Silfra": "Southern", "VE|Los Roques": "Federal Dependencies",
    "MV|Maaya Thila": "Alif Alif", "MV|Manta Night Dive (Fesdhoo)": "Alif Alif", "MV|Rangali Madivaru": "Alif Dhaal",
    "MV|Kuda Rah Thila": "Alif Dhaal", "MV|Kakani": "Baa", "PW|Blue Corner": "Koror", "TO|Humpback Whales": "Vavaʻu",
    "MH|Bikini Atoll": "Ralik Chain", "MH|USS Saratoga": "Ralik Chain", "CY|Zenobia": "Larnaca",
    "BS|Ben's Cave": "East Grand Bahama", "BS|Tiger Beach": "West Grand Bahama",
}


def key(text):
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    for word in (" province", " district", " region", " parish", " governorate"):
        text = text.removesuffix(word)
    return text.strip()


def km(lat1, lon1, lat2, lon2):
    a, b, c, d = map(math.radians, (lat1, lon1, lat2, lon2))
    return 12742 * math.asin(math.sqrt(math.sin((c - a) / 2) ** 2 + math.cos(a) * math.cos(c) * math.sin((d - b) / 2) ** 2))


def main():
    if len(sys.argv) != 2: sys.exit("usage: nearest-towns.py <cities.json package folder>")
    here = os.path.dirname(os.path.abspath(__file__))
    resources = os.path.join(here, "../../PelagicKit/Sources/PelagicKit/Resources")
    towns = json.load(open(os.path.join(sys.argv[1], "cities.json"), encoding="utf-8"))
    admin = {a["code"]: a["name"] for a in json.load(open(os.path.join(sys.argv[1], "admin1.json"), encoding="utf-8"))}
    states = json.load(open(os.path.join(resources, "Subdivisions.json"), encoding="utf-8"))
    result, unused = {}, set(TOWN_FIXES) | set(STATE_FIXES)
    for row in csv.DictReader(open(os.path.join(here, "sites.csv"), encoding="utf-8", newline="")):
        country, site = row["country_code"].strip(), f"{row['country_code'].strip()}|{row['name'].strip()}"
        unused.discard(site)
        near = sorted(((km(float(row["latitude"]), float(row["longitude"]), float(t["lat"]), float(t["lng"])), t["name"], t["admin1"])
                       for t in towns if t["country"] == country))
        near = [t for t in near if t[0] <= LIMIT_KM]
        fix = TOWN_FIXES.get(site)
        if fix is not None:
            near = [t for t in near if t[1] == fix]
            if fix and not near: sys.exit(f"{site}: {fix} is not a GeoNames town within {LIMIT_KM} km")
        entry = {}
        if near: entry["city"] = near[0][1]
        if not row["state"].strip():
            names = [name for _, name in states.get(country, [])]
            wanted = STATE_FIXES.get(site) or (admin.get(f"{country}.{near[0][2]}", "") if near else "")
            match = [name for name in names if wanted and key(name) == key(wanted)]
            if site in STATE_FIXES and not match: sys.exit(f"{site}: {wanted} is not in Subdivisions.json")
            if match: entry["state"] = match[0]
        if entry: result[site] = entry
    if unused: sys.exit(f"fixes for sites that are not in sites.csv: {sorted(unused)}")
    with open(os.path.join(here, "towns.json"), "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    print(f"{sum('city' in e for e in result.values())} towns and {sum('state' in e for e in result.values())} states for {len(result)} sites")


if __name__ == "__main__":
    main()
