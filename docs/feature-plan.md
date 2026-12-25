# Feature plan: matching and beating rival dive logs

Decision record (Serge, 2026-12-15). Start any of the features below from here.

## Why

We compared Pelagic with Dyvo (iPhone dive log, launched July 2026, App Store
id6786026473, getdyvo.com, checked 2026-12-15). Serge's calls:

- **Give more away free than rivals.** Trips, buddy dives, buddy sharing and
  the Gear Locker itself are now free; gear service reminders stay Pro. Dyvo's free tier allows one import and one piece of gear (Serge
  checked in the app); Pelagic's imports are free and unlimited.
- **Match Dyvo on:** Bluetooth download, paper logbook scanning, badges,
  widgets, Apple Health import, the Lock Screen dive timer and a "divability"
  score. Also build dive planning, and make stats as deep as Slopes or Flighty.

Dyvo's pricing, for reference: Pro $6.99/month, $39.99/year, $129.99 lifetime.
Its free tier includes unlimited manual logging, all badges, trips, buddy
links, CSV export and marine warnings. Re-check before relying on it.

## What Dyvo's screens show (Serge's screenshots, 2026-12-15)

Serge sent screenshots of Dyvo (Globe, Logbook, Stats, Profile, Pro paywall,
Add Gear, Data & Credits, Badges). What they show, and what we do about it:

- **Stats tab, free:** an all-time world map of dive spots, sites and regions
  counts, dives / bottom time / deepest tiles, Year in Review, badge progress
  ("Next: 50 Dives, 34/50"). "This Year" and "12 Mo" are Pro. Their map said
  "0 regions" while the Globe said "1 region". *Ours:* every time range free
  (all time, this year, last 12 months, any year, any trip). Advanced charts
  and breakdowns stay Pro. One definition of "region" used everywhere, with tests.
- **Badges:** 60 round medals in a 3-column grid, unlocked with dates, locked
  dimmed with the rule ("Log 50 dives"). Categories: dive counts, depth,
  dive time and total hours, night/dawn, wreck/drift/shore/boat/freshwater,
  nitrox/trimix, species counts and single species (shark, turtle), sites and
  regions, streaks (days in a row, every month of a year), gear and notes.
  3D medal art is Pro. *Ours (Stamps):* never reuse their names or art. Make
  them a dive passport: stamps look like inked logbook stamps, not medals,
  and lean on what only we have: registry lists (Top 100 and the others),
  confirmed sites, life list families, measured conditions (cold water,
  current), tech dives, gear service kept up. Thresholds are stored in metric
  and shown in the diver's units; imperial depths round to the nearest 5 ft
  (30 m shows as 100 ft).
- **Pro paywall:** dive planning (slack, current, tides, daylight, divability),
  unlimited import, every stat, and "good stuff" (3D medals, clean Year in
  Review, card styles, 10 photos a dive). 7-day trial, then $39.99/year.
- **Add Gear:** name, type, brand, model, serial, purchased, photo; "Track
  service" is Pro. This is the same split we chose; our catalog picker and
  specs go further.
- **Profile:** share-a-link to add buddies, certifications, gear, totals. It
  shows the diver's email on the profile; ours must not.
- **Globe and Logbook:** dark satellite globe with dive dots and a swipeable
  card of recent dives; logbook with search, Type/Year filters, a totals card
  and LOGGED/BOAT pills.
- **Data & Credits:** they ship **libdivecomputer 0.9.0 unmodified under
  LGPL-2.1**, offering source and relink materials on request. That is a
  working App Store precedent for our open libdivecomputer decision (a legal
  check is still needed). Data: WoRMS and OBIS (species), NOAA World Ocean
  Atlas (typical water temperature by month and depth), NASA GOT5.5 tide
  model (offline tides where no station covers the site), NOAA CO-OPS (US tide
  and current stations), NWS (marine warnings), game-icons.net (CC BY 3.0
  silhouettes). Worth checking each for our own use; all but the icons are
  public domain or CC BY 4.0, per that screen.

## Serge's direction (2026-12-15, after the screenshots)

**Home screen.** The Dive Log opens on a globe: the globe takes the top half
and the dive list the bottom half. Scrolling the list up grows it to fill the
screen, and the search bar appears in that full-screen list. Tapping the globe
opens it full screen with one dive card at the top; the list stays scrollable,
vertically, one dive at a time (no sideways card carousel like Dyvo's). Light
or dark follows the system setting. Tab icons in the same spirit as Dyvo's
(simple SF Symbols: globe, book, chart, person).

**Tabs.** No Map tab (Serge, 2026-12-15): the globe on the Dive Log replaces
it, and Stats takes its place. Tabs: Dive Log (globe + list), Stats, Gear
Locker, Friends. The Map tab's layer settings (My Dives, Top 100, All Dive
Sites, named lists; PreferencesStore "map.layers") move to the full-screen
globe's settings button.

**Search.** Every term is searchable: site, place, buddy, notes, species,
gear, tags.

**Totals and stats.** Keep totals cards (like Dyvo's dives / bottom time /
deepest). Stats go by year with tabs (All-Time, 2026, 2025, ...) like Flighty's
Passport and Slopes, split into three groups: **Dive records and stats**,
**Locations and places**, **Life and environment**.

### Stats page layout (from Serge's Flighty and Slopes screenshots, 2026-12-15)

Borrow the structure, not the art. Every number taps through to its dives.

- **Year tabs** across the top: All-Time, then each year with dives, newest
  first (Flighty). The whole page follows the chosen tab.
- **Passport hero card** (Flighty Passport): world map with the period's dive
  pins, a strip of country flags (+N), and big numbers: dives, time
  underwater (as days and hours), deepest, sites, countries. A share button.
  A machine-readable-style line at the bottom with the diver's name and the
  period is a nice touch, in our own design.
- **Cards, one per stat, each with its own Share button and "Show More"**
  (Flighty): a big headline number, a short breakdown, then a chart or a
  ranked bar list.
- **Records grid** (Slopes): two columns of tappable tiles, e.g. deepest,
  longest dive, coldest and warmest water, longest day underwater, most dives
  in a day, best SAC.
- **Compare** (Slopes): "vs 2025, vs 2024, ..." chips; small cumulative line
  charts through the year for dives, time underwater, sites and species, with
  the difference in red or green.

Cards by group:

1. **Dive records and stats:** Dives (boat / shore / night split; per year,
   month or weekday chart), Time underwater (total; in days and weeks;
   average dive; longest and shortest dive), Depth (deepest, average max,
   depth bands chart), records grid, gas (air vs nitrox; SAC trend).
2. **Locations and places:** top sites (ranked bars), countries and
   territories with flags and continent tiles with %, registry list progress
   (e.g. Top 100: 7 of 100), dive centres and boats, a "Dived with" list of
   buddies (Slopes' "Rode With").
3. **Life and environment:** species seen and new this period, top species,
   animal groups, water temperature range and chart, visibility, salt vs
   fresh, day vs night, moon and tide at dive time.
4. **Gear** (like Flighty's aircraft stats): most-used computer, regulator,
   BCD and suit, with dives and hours each.

**Built (2026-12-15, Serge: Stats together with the globe home):**
`PelagicKit/Stats/DiveStats.swift` (all numbers, per period, tested),
`DiveSearch.swift` (search any term), `WorldMap.json` from
`scripts/stats/make-world-map.py` (Natural Earth land + continents). Screens:
Stats tab (`Features/Stats`), Dive Log home with the globe (`LogbookView`),
full-screen globe with the vertical dive-card pager (`DiveMapView`, map
layer settings kept there). The Map tab is gone. Not yet: tapping a ranked
row to see its dives, tide at dive time.

Free vs Pro: every year tab, the hero card, totals, records and ranked lists
are free. Pro (`advancedStats`): the Compare charts, per-month/weekday charts,
SAC trend and the depth and temperature charts.

**Stamps.** A stamp for each milestone, shown on one screen, and openable as a
passport-style logbook graphic with the stamps inked on its pages, which is
also the share card. Keep the first dive, 10, 25, 50, 100... pattern, and give
a stamp for every new certification or specialty.

**Approved (Serge, 2026-12-15).** The proposed list below is approved.

- **Country stamps:** one for every new country. Claude's call: the stamp
  shows the country's outline (ink, like a real entry stamp) with its name and
  the entry date; the flag shows on the small grid tile. Outlines would come
  from Natural Earth (public domain), simplified and bundled (Serge approved,
  2026-12-15).
- **Built (2026-12-15):** rules in `PelagicKit/Stamps/StampBook.swift` (computed
  from dives, certifications, the site registry and the life list; nothing
  stored), passport placement in `PassportLayout.swift` (seeded by stamp id,
  so pages look the same on every device), outlines in
  `Resources/CountryOutlines.json` made by `scripts/stamps/make-country-outlines.py`
  from Natural Earth 10m Admin 0 Countries (public domain, credit:
  "Made with Natural Earth"). Screens: Profile > Stamps (grid, detail sheet,
  Open Passport with Share). Stamps are free.
- **Serge's notes on the first build (2026-12-15):** list-site stamps hidden
  until designed (`includeListStamps`); round stamps curve the name over the
  top and the date under; dive counts show a tank; certifications show the
  agency in big letters with the course above; country outlines fill the
  stamp, faint, under curved text (US shows the lower 48), flag beside the
  name; every count stamp has its own picture; country counts are Tourist 5,
  Explorer 10, Adventurer 25; site counts Casual Diver, Reef Roamer, Ocean
  Explorer; boat = motor boat, wreck = shipwreck, cave = cave drawing; tiles
  always show the name with the date under it, art level across a row; outer
  rings worn on one seeded side. Passport (after Flighty's): cover, page-curl
  pages, hologram view, a header per page and the app's name punched at the
  foot with the diver's name under it; first page "Certification Stamps" (big
  then small), then one group per page, empty groups skipped. Background is a
  passport sequence for now; our own passport style comes later.
- **Registry-list sites (Top 100 etc.):** each gets its own unique design,
  made later in batches. Until then a shared placeholder stamp.
- **Sizes in the passport:** certification stamps biggest, specialties next,
  everything else smaller. On the Stamps screen all tiles are one standard
  size; tapping a stamp opens its full design.
- **Hand-stamped look:** in the passport each stamp sits slightly off centre
  and askew, like stamps pressed by hand. The tilt and offset come from the
  stamp's id (seeded, in PelagicKit, tested), so a page looks the same every
  time and on every device, and stamps never fully cover each other.

### Proposed stamps (Claude's suggestions, for Serge to edit)

Thresholds are stored in metric and shown in the diver's units. Names are our
own; none are taken from Dyvo.

- **Milestones:** First Splash (first dive), then 10, 25, 50, 100, 250, 500
  and 1,000 dives.
- **Certifications:** one stamp per certification and specialty on the
  profile, dated by its card. Agency-neutral art, no agency logos.
- **Depth:** 18 m (60 ft), 30 m (100 ft), 40 m (130 ft) "down" stamps.
- **Time:** first 60-minute dive; 10, 50 and 100 hours underwater; a full day
  (24 h) and a full week (168 h) underwater.
- **Light:** First Light (dawn dive), After Dark (night dive), from the sun tags.
- **Dive types:** wreck, drift, shore, boat, freshwater, cave/cavern, altitude.
- **Water:** Cold Blooded (water 10 °C or colder), Bathwater (29 °C or warmer),
  Against the Current (a strong-current dive).
- **Gas:** Green Tank (first nitrox), Mixed Bag (first trimix, Pro tech).
- **Places (the passport):** an entry stamp for every country dived, and one
  for each registry-list site (Top 100 and the others), plus list progress
  (5, 10, 25 of a list).
- **Life:** first species on the life list, then 10, 50, 100, 250 species; a
  first for each animal group in our species catalog (sharks, rays, turtles,
  octopus, nudibranchs and so on).
- **Streaks and people:** dives on 3 and 7 days in a row; diving in every month
  of a year; first buddy dive; 10 dives with the same buddy; first shared trip.
- **Logbook care:** notes on 25 dives; photos on 25 dives.

## Free or Pro

Proposed by Claude, not yet confirmed by Serge. Follow the CLAUDE.md rule:
free features never touch `ProFeature`.

| Feature | Free | Pro |
| --- | --- | --- |
| Stamps (badges) | all stamps | 3D/animated stamp art (later, if made) |
| Stats | every year tab, hero card, totals, records, ranked lists | Compare charts, month/weekday charts, SAC trend, depth and temperature charts (`advancedStats`) |
| Widgets, Lock Screen dive timer | yes | |
| Apple Health import | yes (it is file/computer import) | |
| Paper logbook scan | yes (import) | |
| Bluetooth download | yes (dive computer sync) | |
| Divability score | today's score for a site | multi-day forecast (`conditions`) |
| Dive planning | | yes (new `divePlanning`) |
| Gear Locker (items, kits, usage) | yes (Serge, 2026-12-15) | service schedules and reminders (`gearMaintenance`) |

## How each is built

Logic goes in PelagicKit with tests (the spec for Android and the web);
Apple-only APIs stay in thin app-side adapters.

### 1. Stamps (our badges)
- Called **Stamps**, never "badges" (Dyvo's word; Serge, 2026-12-15), after the
  stamps dive shops put in paper logbooks. Code name `Stamps`.
- `Stamps/`: stamp rules as data (id, title, rule, tiers), evaluated over the
  whole logbook by a pure function, so they are awarded retroactively and
  recomputed, never stored. Earned date = date of the dive that crossed the line.
- Rules from what we already log: dive counts, depth, time underwater,
  countries/sites, night dives (sun tags), nitrox, species on the life list,
  registry lists (Top 100 etc.), gear, buddies, trips.
- Stamp art is our own. Never use agency or brand marks.

### 2. Stats (Slopes / Flighty style)
- `Stats/`: one `LogbookStats` value from dives + gear + sites + species:
  totals (dives, hours, deepest, longest, coldest), per year/trip/site/country/
  buddy/gear, records with the dive that set them, SAC trend, depth and
  temperature histograms, "passport" of countries and sites.
- A Stats tab with a hero card, then sections; every number taps through to the
  dives behind it. Year in Review reuses the same value.
- No dependency: Swift Charts and MapKit.
- **Trends** (Serge, 2026-12-15: "how much better the air consumption gets, how
  much better the buoyancy is"): `Stats/DiveTrends.swift` compares the earliest
  third of the dives that have a measure with the latest third (at least 4
  dives; changes under 3 % count as steady). Measures: SAC and RMV (lower is
  better), buoyancy = depth wobble (RMS distance, m, between the depth and its
  own centred two-minute average, deeper than 3 m, needs 5 min of samples;
  slow planned level changes barely count, yo-yoing does), fastest ascent over
  30 s, share of dives with a safety stop (logged, or 3+ min at 3–6 m after the
  deepest point), and lead carried. The verdicts are free; the charts are Pro
  (`advancedStats`).
- Serge's notes 2026-12-18: weight dropped from Trends (it follows the suit
  and gear); safety stops count only dives of 30 ft (9.1 m) or deeper; trend
  lines are a Gaussian-smoothed curve (`DiveTrends.smoothed`), single dives
  as faint dots. Depth stats by dives or by time at depth (`DepthBand.seconds`
  from each dive's profile). Month labels three letters; newest year on the
  left. No water temperature chart (the numbers stay). Passport: two short
  groups may share a page; the hologram follows the phone's tilt (Core Motion).
  Globe: movable at half and full; Day (default) or Night; opens on the latest
  dive or a chosen continent or ocean (`GlobeStart`); glowing dots, logbook
  green, map lists their colour (orange first), site lists orange, planned blue.
- Stamps & Passport sit on the Stats page under the hero card (one button to
  the stamps, where the passport opens).

### 3. Widgets and the Lock Screen dive timer
- New widget extension target (WidgetKit + ActivityKit). Adding a target means
  editing `project.pbxproj`; do it once, carefully, and verify it builds.
- Widgets: dive count, last dive, next planned dive, days since last dive,
  gear due. The data comes from a snapshot the app writes to a shared container.
- Dive timer: a Live Activity (Lock Screen and Dynamic Island) started from the
  app or a Shortcut, counting surface interval or dive time; ends into a draft log.
- Siri and Shortcuts through App Intents ("Log a dive", "Start dive timer").
- Checked 2026-12-24: Apple's capability table (developer.apple.com/help/account/
  reference/supported-capabilities-ios) allows App Groups and HealthKit on a free
  account. Live Activities and App Shortcuts need no capability. Push updates and
  the Siri capability do need a paid account; we use neither.
- Built 2026-12-24, except the next planned dive widget, which needs dive plans
  (section 7) merged first. How it works: docs/widgets-timer-health.md.

### 4. Apple Health import (Apple Watch Ultra)
- HealthKit underwater depth and water temperature samples, grouped by the
  underwater diving workouts, mapped into `DiveLog` with a profile.
- Mapping and grouping live in PelagicKit (`Import/HealthDiveMapper`), tested
  with recorded sample data; the HealthKit reader is app-side.
- Checked 2026-12-24: any iPhone app may read `underwaterDepth` and
  `waterTemperature` (iOS 16+) once the diver allows it. Only the ordinary
  HealthKit capability is needed, which a free account has. The special depth
  entitlement is for apps that measure depth live on the watch.
- Built 2026-12-24: docs/widgets-timer-health.md.

### 5. Paper logbook scan
- VisionKit document camera + Vision text recognition (on device, offline, no
  dependency, handwriting included).
- PelagicKit `Import/PaperLogParser`: recognised text lines -> draft dives
  (date, site, depth, time, tank pressures, buddy, notes), with units detected
  and converted to metric. The diver reviews every draft before saving.
- Tests use typed-out pages with placeholder data. Real log pages still to try
  (Serge can supply photos).
- Built 2026-12-24: how it works and its limits are in docs/paper-logbook-scan.md.

### 6. Divability score and marine warnings
Built: see `docs/divability-and-planning.md`.

- `Conditions/Divability`: a 0-100 score from waves, swell period, wind,
  current, rain and visibility hints, using the Open-Meteo marine and weather
  forecasts we already call (`ConditionsProvider`). The bands are the app's own
  guide, labelled as such, never safety advice.
- Tides from the existing tide work; US marine warnings from the National
  Weather Service API (public domain).
- Open-Meteo's free tier is non-commercial: the paid plan is needed before
  launch (see docs/conditions.md).

### 7. Dive planning
Built: see `docs/divability-and-planning.md`.

- Plan a dive at a registry or own site on a date: divability by day, tide and
  slack windows, sun and moon, water temperature, likely species, the default
  gear kit as a checklist, and a gas plan from the diver's own SAC history.
- A planned dive turns into a pre-filled draft log afterwards.
- No-stop planning for air and nitrox (Serge, 2026-12-25, replacing the earlier
  rule against it): Bühlmann ZH-L16C, his choice of model. Dive time worked out
  from max and average depth, no-stop limits, ppO2, surface intervals, several
  dives per plan, and a max time chart in 1 m or 5 ft steps.
- Still not planned: decompression stops, helium, rebreathers, altitude.

### 8. Bluetooth download (v2)
- Plan and per-brand status: docs/dive-computer-support.md.
- Needs Serge's OK for libdivecomputer (LGPL-2.1) and a legal check on shipping
  it in an App Store app. Dyvo has shipped Bluetooth download since August 2026.

## Order

1. Stamps and stats (pure PelagicKit, testable anywhere).
2. Paper logbook scan.
3. Apple Health import (after the spike).
4. Widgets, Lock Screen timer, Shortcuts (after the signing check).
5. Divability score, then dive planning.
6. Bluetooth download, once libdivecomputer is approved.
