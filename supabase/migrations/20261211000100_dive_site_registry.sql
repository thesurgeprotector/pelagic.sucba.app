-- Dive site registry: columns for the starter list and the site page.
--
-- The app bundles the same rows (PelagicKit Resources/DiveSites.json), so
-- site search and site pages work offline. Both come from
-- scripts/dive-sites/make-dive-sites.py; ids are UUID v5 of
-- "site|country_code|name", the same in both places. See docs/dive-sites.md.

alter table public.dive_sites
  -- State, province or region, e.g. "Queensland". `region` holds the area
  -- (island, reef system, park), the same as DiveLocation.region.
  add column state_region  text,
  -- How close the pin is to the dive: the site itself, the island or reef
  -- it is on, or only the town, park or region.
  add column pin_precision text not null default 'site' check (pin_precision in ('site', 'nearby', 'area')),
  -- SiteType raw values in PelagicKit (reef, wall, wreck, drift, ...).
  add column site_types    text[] not null default '{}',
  -- Curated lists the site is in: 'top100' (SCUBA Travel), 'scubadiving100'
  -- (Scuba Diving magazine), 'natgeo21' (National Geographic). See
  -- docs/dive-sites.md.
  add column lists         text[] not null default '{}',
  -- Wikimedia Commons search for the site page's photo slider. Checked by hand
  -- to return photos of the dive itself; null means no photos. Photos are fetched when the page opens,
  -- never stored.
  add column photo_search  text,
  -- Description, access, best months, level, specialties, depth, water
  -- temperature, visibility, current, hazards, park rules, getting there
  -- and dive shops: the shape of SiteDetails in PelagicKit, each site's
  -- with its own sources. Null until researched. max_depth_m copies
  -- depthMaxMeters for queries.
  add column details       jsonb check (details is null or jsonb_typeof(details) = 'object'),
  -- The mapped shape of a large site (reef, atoll, island, bay) from
  -- OpenStreetMap, simplified to about 50 m; null draws a circle around
  -- the pin. Divers' submissions can carry one too.
  add column outline       geography(MultiPolygon, 4326),
  -- When no reef shape is mapped, the outline is the border of the park or
  -- marine protected area the site lies in; this names it. Null otherwise.
  add column outline_area  text check (outline_area is null or outline is not null),
  -- URLs backing the pin and the listing.
  add column sources       jsonb not null default '[]'::jsonb check (jsonb_typeof(sources) = 'array'),
  add column verified_on   date;

-- Approved sites are public reference data: readable signed out too, like
-- the gear catalog. Signed-in divers still see their own pending submissions
-- through "sites: read approved or own".
create policy "sites: read approved (signed out)" on public.dive_sites for select to anon
  using (status = 'approved');

grant select on public.dive_sites to anon;
