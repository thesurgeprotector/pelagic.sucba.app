# Dive site registry

The shared list of dive sites (pillar 4). It starts with 100 well-known sites and grows as divers submit sites for review.

## Where it lives

- Source (edit this): `scripts/dive-sites/sites.csv`, one row per site. Columns: `rank` (place in the list the starter set came from; reference only, not shown in the app), `name`, `area` (island, reef system, park or town), `state`, `country_code` (ISO 3166-1 alpha-2), `latitude`, `longitude`, `pin`, `pin_source`, `types`.
- Generated (do not edit by hand): `PelagicKit/Sources/PelagicKit/Resources/DiveSites.json` (bundled, so search and site pages work with no signal) and `supabase/migrations/20261211000200_dive_site_seed.sql`. Regenerate with `python3 -I scripts/dive-sites/make-dive-sites.py`. Once that seed has been applied to the live database, put changed or new rows in a new seed migration instead of editing it.
- Table: `public.dive_sites` (`20261207000000_initial_schema.sql`, columns added in `20261211000100_dive_site_registry.sql`). Approved rows are readable by everyone, signed in or not. Divers can submit sites, which stay `pending` and private to them until reviewed with the service role. Dives link with `dives.site_id` (payload `location.siteID`).
- Ids are UUID v5 of `site|country_code|name` (lowercased) in a fixed namespace (`DiveSiteRegistry.id(countryCode:name:)`), the same in the app, the database and any future platform. Renaming a site changes its id, so dives linked to the old id lose the link: rename only before release, or keep the old row.

## The starter list (2026-12-11)

The 100 sites are SCUBA Travel's "World's Top 100 Dive Sites" (reader vote, published 2026-08-28, https://scubatravel.co.uk/topdiveslong.html). Serge asked for a top 100 to start from and will edit it. Names follow that list, lightly cleaned up. The types (reef, wall, wreck, drift…) come from the list's own descriptions. The ranking order is SCUBA Travel's work, so the app credits the list but does not show the rank.

## Pins

Every pin comes from the Wikipedia or Wikidata coordinates named in `pin_source`, checked 2026-12-11; none are typed from memory. `pin` says how close it is:

- `site`: the site's own coordinates (a wreck, a named reef, a blue hole).
- `nearby`: the island or reef the site is on (Barracuda Point uses Sipadan).
- `area`: only the town, park or region (Navy Pier uses Exmouth). The site page says so.

Sites with no coordinate source of their own (most named spots on a reef or island) are `nearby` or `area`. A better pin needs a source: replace `latitude`, `longitude`, `pin_source` and set `pin` to `site`.

## Not yet

- Depths, descriptions, conditions and photos: nothing is filled without a source.
- Submitting a site or an edit from the app, and reviewing submissions. Editing will be a Pro feature (`ProFeature.siteRegistry`); reading sites and choosing one for a dive stay free.
- Syncing the registry down from Supabase: the app uses the bundled copy for now.

### Units in written text

Details text (summary, hazards, entry notes, park rules, getting there,
commonly seen) is always written in metric: `m`, `km`, `km²`, `°C`, with a
space before the unit and `–` for ranges ("18–24 m"). The app converts those
measurements to the diver's units when it shows them
(`UnitPreferences.localizingMeasurements(in:)`), so the text matches the
Conditions rows. Other platforms should do the same.
