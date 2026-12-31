# Dive site registry

The shared list of dive sites (pillar 4). It starts with the sites on three published "best dive sites" lists (195 sites) and grows as divers submit sites for review.

## Where it lives

- Source (edit this): `scripts/dive-sites/sites.csv`, one row per site. Columns: `rank` (place on SCUBA Travel's top 100; reference only, not shown in the app), `name`, `area` (island, reef system, park or town), `state`, `country_code` (ISO 3166-1 alpha-2), `latitude`, `longitude`, `pin`, `pin_source`, `types` (may be empty when no source says what kind of dive it is), `photo_search` (see Photos) and `lists` (other lists the site is on, `id:place;id:place`).
- Generated (do not edit by hand): `PelagicKit/Sources/PelagicKit/Resources/DiveSites.json` (bundled, so search and site pages work with no signal) and `supabase/migrations/20261211000200_dive_site_seed.sql`. Regenerate with `python3 -I scripts/dive-sites/make-dive-sites.py`. Once that seed has been applied to the live database, put changed or new rows in a new seed migration instead of editing it.
- Table: `public.dive_sites` (`20261207000000_initial_schema.sql`, columns added in `20261211000100_dive_site_registry.sql`). Approved rows are readable by everyone, signed in or not. Divers can submit sites, which stay `pending` and private to them until reviewed with the service role. Dives link with `dives.site_id` (payload `location.siteID`).
- Ids are UUID v5 of `site|country_code|name` (lowercased) in a fixed namespace (`DiveSiteRegistry.id(countryCode:name:)`), the same in the app, the database and any future platform. Renaming a site changes its id, so dives linked to the old id lose the link: rename only before release, or keep the old row.

## The starter list (2026-12-11)

The 100 sites are SCUBA Travel's "World's Top 100 Dive Sites" (reader vote, published 2026-08-28, https://scubatravel.co.uk/topdiveslong.html). Serge asked for a top 100 to start from and will edit it. Names follow that list, lightly cleaned up. The types (reef, wall, wreck, drift…) come from the list's own descriptions. The ranking order is SCUBA Travel's work, so the app credits the list but does not show the rank.

## Lists (2026-12-12)

Serge asked for three lists. A site on several lists is one site with several entries in `lists`, never a copy:

| id | List | Sites |
|---|---|---|
| `top100` | SCUBA Travel, World's Top 100 Dive Sites (reader vote, 2026), https://scubatravel.co.uk/topdiveslong.html | 100 |
| `scubadiving100` | Scuba Diving magazine, 100 Best Scuba Diving Sites on the Planet (2018), https://www.scubadiving.com/de/100-best-scuba-diving-sites-planet | 101 (its Brothers Islands entry covers Big and Little Brother) |
| `natgeo21` | National Geographic, The best dive sites around the world (Carrie Miller, 2019), https://www.nationalgeographic.com/travel/article/best-dive-sites | 21 |

Merges where a list names a spot inside a site already listed: Marilyn's Cut into Bloody Bay Wall, P29 Patrol Boat into Ċirkewwa, Wall Street into Tubbataha Reefs, The Zoo into Wakatobi, Manta Heaven and Nat Geo's Kona manta pick into Manta Ray Night Dive (Kona). Picks that name a whole region (Raja Ampat, Galápagos Islands, Ross Sea, Tuamotu Islands, Puerto Rico) are their own sites. Animal encounters (Sea Lions, Sperm Whales, The Sardine Run) keep the list's name and an area pin. Humpback Whales (Vava'u, Tonga) was dropped (Serge, 2026-12-31): scuba diving with humpbacks isn't allowed in Tonga. Serge's 2026-12-31 shapes: Sperm Whales is the water from Dominica's west shore 3 miles out to sea between his two points; The Sardine Run is a narrow oval (about 372 by 16 km) between his two points off the Wild Coast, clear of land; Puerto Rico is a region outlined 5 miles off the main island's shore (Desecheo, with Las Pezones, lies outside it). Removed sites are deleted by the generated migration.

The place on each list stays in the CSV for reference; the app shows only which lists a site is on (badges under the location, one Map Settings toggle per list). National Geographic's book "100 Dives of a Lifetime" is next: Serge will type its entries in batches. Add it as a new entry in `LISTS` in the script.

## Photos

The site page's photo slider loads free-licence photos from Wikimedia Commons while the page is open; nothing is stored (`SitePhotos.swift`). Only photos of the dive itself (Serge, 2026-12-12): `photo_search` is a Commons file search checked by hand to return photos of that site (29 sites so far); empty means no slider. Photos merely taken nearby, maps and photos from orbit are not used. Each photo shows its author and licence and opens its Commons page. Divers' own uploads will join later.

## Pins

Every pin comes from the source named in `pin_source`; none are typed from memory. Serge chose OpenStreetMap first, Wikipedia/Wikidata as fallback (2026-12-12), after pins landed on land (Point Lobos) or in port (Eureka Oil Platform).

- `osm:node/…`, `osm:way/…` or `osm:relation/…`: a mapped dive spot, wreck, reef, pass or platform in OpenStreetMap, found by name with Nominatim near the old pin and checked by hand (51 sites, 2026-12-12; Hussar Point uses the point itself, `nearby`; Deacon's Reef is pinned "nearby" at Lauadi village, where the reef is dived from). OpenStreetMap data is ODbL: the app credits "Pin: OpenStreetMap" and "© OpenStreetMap contributors" on every site page that uses one, and on the site list.
- An https page that publishes the coordinates (2026-12-12): NOAA's wreck record (Caribsea), Palm Beach County's reef list (M/V Castor), PADI dive site pages (Punta Sur, El Aguila, Margate Bay, Castle Rock, Cannibal Rock, Tiger Beach, First Cathedral, The Rapadura, and the Vis B-24 page for Tulsamerican as `nearby` since PADI doesn't name the plane), Explore Cayman (Captain Keith Tibbetts, `nearby`), Yachtway (Bloody Bay Wall; OpenStreetMap's bay centre fell over the island). Constandis uses its Wikipedia article. The app shows "Pin: <site>". Each was checked to fall in the water against Natural Earth land polygons; published points that fell on land (Scotts Head Point, Kona's Garden Eel Cove) or that sit kilometres from the named place (PADI's Arborek Jetty, rounded Peleliu Wall) were not used.
- Otherwise an English Wikipedia title or a Wikidata id (checked 2026-12-11). Sha'ab Rumi South uses the Precontinent II article (Continental Shelf Station Two), the habitat on that reef.

`pin` says how close it is:

- `site`: the dive's own coordinates (a wreck, a named reef or pass, a blue hole, the Eureka platform).
- `nearby`: the island or reef the site is on (Barracuda Point uses Sipadan).
- `area`: only the town, park or region. The site page says so.

Outlines (Serge, 2026-12-12): where OpenStreetMap maps the reef, atoll, island or bay a `nearby`/`area` site sits on, the site carries that shape (`outlines.json`, hand-checked ids in `outline-ids.csv`, fetched with `fetch-outlines.py` and simplified to ~45 m, then `centre-pins-on-outlines.py` puts the pin at its centre). The map draws it as a dashed, shaded outline. 36 sites have one. Islands are only used when small or when the site is the island itself; a spot on a big island keeps its circle. Tubbataha's OpenStreetMap reefs sit several km off the atolls in Apple's imagery, so they were dropped. Where no shape of the site itself is mapped, the border of the park or marine protected area it lies in is the fallback (Serge, 2026-12-12): the `park` column of `outline-ids.csv` names it, the site keeps its own rough pin and source (inside the park), the park's OpenStreetMap object is added to its sources, and the page header says "Outline of <park>" instead of "Outline of the whole site" (`RegistrySite.outlineArea`, column `dive_sites.outline_area`). 9 sites use a park border: Tubbataha, Ras Mohammed, Apo Reef, Wakatobi, Los Roques, Jardines de la Reina, Ningaloo Reef, Protea Banks and Palancar Bricks (Arrecifes de Cozumel). Aldabra uses OpenStreetMap's atoll shape, and Kuba Island (Kerama) its island shape: its old pin came from the Wikipedia title Kuba-jima, which redirects to the Senkaku Islands, 400 km away. iSimangaliso's marine protected area (185 km of coast) was too large for Sodwana Bay and Seven Mile Reef. The sites still shown as a circle are listed for Serge in the project files (pelagic/dive-sites/circle-sites.md).

Pins Serge confirms himself use `pin_source` `editor:<date>` (stored as `pelagic:editor/<date>`, `PinSource.editor`, shown as "Pin: confirmed by the <app> team", not a link). Confirmed 2026-12-12: Yellow Wall (-8.80258, 119.67344, off south Rinca), then Shark and Yolanda Reef, Hin Muang, East of Eden and Gordon Rocks (Serge confirmed PADI's or Aussie Divers Phuket's published spots) and Fantasy Reef (8.6558, 97.6376, Serge's own; Natural Earth's coarse coastline puts it 270 m inland on Similan Island 8, which is expected for a reef by the shore).

Database changes after the applied seed (20261211000200, merged 2026-12-12) go in a new migration per batch: `make-dive-sites.py --migration <yyyymmddhhmmss>_dive_site_updates` upserts every site that differs from origin/main's DiveSites.json. The seed file is never rewritten.

Hand-drawn outlines live in `scripts/dive-sites/drawn-outlines.json` (source `editor:<date>`), merged with the OpenStreetMap ones by `make-dive-sites.py`; `fetch-outlines.py` never touches them. St Johns is the first: drawn first as a peanut around four points Serge gave (2026-12-13), then (2026-12-30, at his ask) as one oval about 32 by 8 km around the same points, each at least 1.3 km inside the edge. Confirmed pins 2026-12-13: Manta Reef, Magic Mountain (Misool, not central Raja Ampat), Ulong Channel, Tao Toi, Arborek Jetty, San Francisco Maru and Verde Island Drop Off (its channel outline waits for round 2). Confirmed 2026-12-14: Great White Wall, YO-257, Cane Bay Wall, Sunken Moai (its summary now says it is a 1994 film prop, per National Geographic), Split Coral Head, Ray of Hope, Great Wall (Utila) and Cedar Pass. Rough area outlines around points Serge gave: Puerto Galera (2026-12-27), Sodwana Bay and Seven Mile Reef (2026-12-30). Puerto Galera's outline has its land cut out (2026-12-30): the OpenStreetMap coastlines of Mindoro (relation 1552289), Medio Island (relation 15443781) and the islets inside it are subtracted, with a hairline slit to each island so the outline stays one ring.

A site can list named dives within it in `details.json` under `spots` (name, depthMinMeters, depthMaxMeters, note; `SiteSpot` in PelagicKit), shown as a "Dives Here" card. Seven Mile Reef's four sections came from Serge (2026-12-30).

A whole diving region gets the site type `region` (Raja Ampat, Serge 2026-12-30): the map shows only its pin, and its page draws the outline (the Raja Ampat Regency border from OpenStreetMap, as a park-style fallback) and lists the registry sites inside it (`DiveSiteRegistry.sites(inRegion:)`). A region needs an outline; divers can't pick the type for their own sites (`SiteType.diverChoices`). Also 2026-12-30: Mary Island is the Mborokua island shape from OpenStreetMap widened 50 m, and Sailfish Safari is an oval 2 miles wide between 21°27′40″ N and 21°32′10″ N; Lama Shoals, Paradise Point and Jana's Wreck are Serge's estimates, kept as area pins.

Only `site` pins are drawn as a pin. `nearby` and `area` sites are drawn as a shaded, dashed circle (3 km and 12 km, a display choice) with a hollow marker, and the site page header says "Exact spot not published", because those coordinates often sit on the island or town (Serge, 2026-12-12). A check of every pin against Natural Earth 10 m land polygons on 2026-12-12 found 57 `nearby`/`area` pins on land; Ningaloo Reef, Raja Ampat and Puerto Rico were region-wide `site` pins and are now `area`.

Not changed in this pass: whole regions (Raja Ampat, Galápagos, Ross Sea, Tubbataha…) and sites OpenStreetMap has no object for, which keep their Wikipedia pin. Rejected matches: a "Purple Rock" for Hin Muang (wrong place), a different spring for Devil's Eye, land points for Punta Sur, park boundaries for Protea Banks and Aliwal Shoal, and a fjord 50 km from Tasiilaq. A better pin needs a source: replace `latitude`, `longitude`, `pin_source` and set `pin` to `site`.

## Drawing outlines in the app (2026-12-31)

Serge asked to look at every outline and draw them himself. **Profile > Dive Site Outlines** steps through every listed site on satellite: approve the outline, drag its points, tap out a new one, draw it freehand, or remove it, with an optional note. Sites shown as a pin or circle are in a second tab.

- Who sees it: reviewer accounts (`SubmissionReviews.isReviewer`), and every debug build, because the phone can't sign in under free signing. Release builds never show it to divers.
- Decisions stay on the device (`OutlineReviewStore`, `Application Support/OutlineReview/decisions.json`) and need no account or signal. **Submit** writes the new ones to `Documents/Outline Submissions/outlines-<time>.json` in the app's container, where they can be copied off a simulator or a connected phone, or shared from the app.
- The file (`OutlineSubmission`): `format` `pelagic-outlines`, `version` 1, and per site `decision` (`approved`, `changed`, `removed`), `rings` (closed, `[latitude, longitude]`, 5 decimals), `basis` (the outline on screen at the time) and `note`.
- Adding them: `python3 -I scripts/dive-sites/apply-outline-submission.py <file.json>` (try `--dry-run` first), then `make-dive-sites.py --migration …` as for any change. Shapes land in `drawn-outlines.json`. A site whose outline changed since it was drawn is skipped and listed. Exact pins, regions and former park borders keep their own pin inside the new shape (`keepsPin`); other pins move to the shape's centre.
- A site is "In the app" once the bundled outline matches what was drawn.

## Nearest town and state (2026-12-25)

Choosing a site fills in its whole place (Serge, 2026-12-25). `nearest-towns.py` writes `towns.json`: the nearest town in the same country within 70 km, from GeoNames (geonames.org, CC BY 4.0, credited on the site list), and the state where `sites.csv` has none. Picks checked by hand are in `TOWN_FIXES` and `STATE_FIXES`. 148 of 195 sites have a town; atolls, open sea and entries that stand for a region have none, and some places have no states. A new site without an entry in `towns.json` gets no town: run the script again. Column `dive_sites.city`, migration `20261225030000_dive_site_towns.sql`. For anything still blank, including divers' own sites, the app asks Apple's map service about the pin when there is a signal.

## Divers' sites and public submissions (2026-12-12)

Serge's ask: when a diver adds a dive site, a toggle lets them submit it to the public list; the team reviews it before it is published; the page credits them by name or as "a <app> user", their choice.

- In the app: Profile > My Dive Sites (and "Add to My Dive Sites…" in the dive's site picker). A site is private until the diver switches on **Submit to public dive sites** and picks the credit: their profile name, or "a <app> user" (`SiteCredit`, built from `Brand.appName`, "an" before a vowel). Sending needs a name, a pin and a country. The form offers the same detail fields as the listed sites (`SiteDetails`) and warns when a public site is within 500 m or has the same name within 25 km. Submitting is free; it is not a `ProFeature`.
- Storage: `DiverSite` in PelagicKit, synced through `public.diver_sites` (the shared synced shape, migration `20261212100000_diver_sites.sql`). The submission rides in the payload (`submission.credit`, `submission.submittedAt`); the team's decision comes back as `submission.review` (`pending` until then, `approved` with `publishedSiteID`, or `rejected` with a note). Only the server writes reviews: the `b_review` trigger replaces any review a device sends, keeps a published site submitted, and resets the review when the diver resubmits (new `submittedAt`).
- Reviewing in the app (2026-12-24): an account listed in `public.reviewers` sees **Profile > Review Submissions**, with the pin on satellite, public sites within 2 km, the details, and a preview of the public page. Publish, or decline with a note the diver sees. The server checks the account on every call (`is_reviewer()`, `pending_site_submissions()`, `decide_site_submission()`, migration `20261224000000_submission_reviews_in_app.sql`), and refuses a decision if the diver changed the site after the reviewer loaded it. Make someone a reviewer in the SQL editor: `insert into public.reviewers (user_id) select id from auth.users where email = '<their account email>';`
- Reviewing in the SQL editor still works (as the project owner): `select * from public.site_submission_queue;` lists pending sites oldest first, with the pin, the credit line and any public site within 2 km. Then `select public.review_site_submission('<id>', true);` publishes, or `select public.review_site_submission('<id>', false, 'Why');` declines with a note the diver sees. Fix typos or the pin by editing the diver's row payload first if needed. The app's roles can't read this view or run this function.
- Publishing copies the site into `dive_sites` with the **same id** (so the diver's dives link to it), status `approved`, `pin_precision` `site`, source `pelagic:diver/<date>` (`PinSource.diver`, shown "Pin: from the diver who submitted it") and `credit` (`{"name": "…"}` or `{"anonymous": true}`). An anonymous credit leaves `submitted_by` empty, so no account is tied to the public row. The site page shows the credit under the location (`RegistrySite.credit`).
- Reaching every diver: apps download published divers' sites from the `community_sites` view (readable signed out) when they open, at most once an hour and only when the list changed, and keep them on the device for offline use (`SiteRegistryStore`). Only sites with a `credit` come this way; the curated sites and their corrections still ship inside the app. On the map they have their own toggle, "Added by Divers". To take one down, set its `status` to `rejected` in `dive_sites`: it leaves devices on their next check.
- A published site can't be withdrawn or re-credited from the app; the diver's own copy still takes edits, which don't change the public page. A declined site can be edited and resubmitted.
- Checks: `supabase/tests/diver_sites_test.sql`, `supabase/tests/submission_reviews_test.sql`, `SubmissionReviewsTests`, `SiteRegistryStoreTests`, `DiverSiteTests` and `SyncEngineTests.diverSitesAndReviewsSync`.

## Not yet

- Depths, descriptions and conditions: nothing is filled without a source. 187 of 195 sites have sourced details; these 8 have none yet because no source was found: Split Rock (Fiji), Barra Reef (Mozambique), Paradise Point and Lama Shoals (Papua New Guinea), Manta Night Dive (Fesdhoo) and Kakani (Maldives), Winter Wonderland (Belize), Two Tree Rock (Indonesia).
- Sites divers add use the same detail fields (`SiteDetails`, stored in `dive_sites.details`) as the starter sites: summary, access, best months, level, specialties, depth, temperature, visibility, current, hazards, entry notes, park rules, getting there, dive shops and sources. The submission form must offer these fields.
- Suggesting an edit to a listed site from the app. Editing will be a Pro feature (`ProFeature.siteRegistry`); reading sites, choosing one for a dive and submitting a new site stay free.
- Downloading corrections to curated sites: they reach devices with an app update.

### Units in written text

Details text (summary, hazards, entry notes, park rules, getting there,
commonly seen) is always written in metric: `m`, `km`, `km²`, `°C`, with a
space before the unit and `–` for ranges ("18–24 m"). The app converts those
measurements to the diver's units when it shows them
(`UnitPreferences.localizingMeasurements(in:)`), so the text matches the
Conditions rows. Other platforms should do the same.
