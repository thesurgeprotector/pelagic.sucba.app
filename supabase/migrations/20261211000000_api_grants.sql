-- Table privileges for the app's roles.
--
-- New Supabase projects no longer grant anon and authenticated access to
-- tables in public by default, so the Data API (PostgREST) refused every
-- read and write. Grant exactly what the app needs; Row Level Security
-- still decides which rows each user can touch. No delete anywhere: sync
-- deletes with tombstones.

grant select, insert, update on public.profiles         to authenticated;
grant select, insert, update on public.logbook_settings to authenticated;
grant select, insert, update on public.dives            to authenticated;
grant select, insert, update on public.gear_items       to authenticated;

-- Site registry: read, and submit for review.
grant select, insert on public.dive_sites to authenticated;

-- Gear catalog: read-only reference data, readable signed out too.
grant select on public.gear_catalog_items to anon, authenticated;
