-- Checks the dive site registry: the starter list is seeded and public,
-- submissions stay pending and private. Plain SQL, so any Postgres with
-- the migrations applied can run it:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/dive_sites_test.sql
--
-- Everything runs in one transaction that is rolled back.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'diver-b@example.com');

create or replace function pg_temp.check(ok boolean, rule text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAILED: %', rule; end if;
  raise notice 'ok: %', rule;
end; $$;

select pg_temp.check(
  (select count(*) = 195 from public.dive_sites where status = 'approved'),
  'the 195 listed sites are seeded and approved');

select pg_temp.check(
  (select bool_and(jsonb_array_length(sources) = 1 + cardinality(lists) + (case when outline_area is null then 0 else 1 end) and verified_on is not null and cardinality(lists) > 0)
     from public.dive_sites where status = 'approved'),
  'every listed site is on a list, credits its pin, each list and any park outline, and has a check date');

select pg_temp.check(
  (select bool_and(cardinality(site_types) > 0) from public.dive_sites where 'top100' = any(lists)),
  'every top 100 site has a type');

select pg_temp.check(
  (select count(*) = 1 and bool_and(lists = array['top100', 'scubadiving100', 'natgeo21']) from public.dive_sites where name = 'Silfra'),
  'a site on three lists is one row with three lists');

select pg_temp.check(
  (select count(*) = 21 from public.dive_sites where 'natgeo21' = any(lists))
  and (select photo_search = 'Thistlegorm' from public.dive_sites where id = '4f97dab6-e5c2-5f92-9e99-e7f011f31eb2'),
  'list membership and photo searches are seeded');

select pg_temp.check(
  (select count(*) = 86 from public.dive_sites where sources->>0 like 'https://www.openstreetmap.org/%')
  and (select pin_precision = 'site' and sources->>0 = 'https://www.openstreetmap.org/node/369170149'
         from public.dive_sites where name = 'Eureka Oil Platform'),
  'exact pins from OpenStreetMap credit the mapped object, and the Eureka pin sits on the platform');

select pg_temp.check(
  (select count(*) = 148 from public.dive_sites where city is not null)
  and (select city = 'Key Largo' and state_region = 'Florida' from public.dive_sites where name = 'Spiegel Grove')
  and (select city is null and state_region = 'Ralik Chain' from public.dive_sites where name = 'Bikini Atoll'),
  'sites have their nearest town, and a state where the list had none');

select pg_temp.check(
  (select pin_precision = 'site' and country_code = 'EG' and 'wreck' = any(site_types)
     from public.dive_sites where id = '4f97dab6-e5c2-5f92-9e99-e7f011f31eb2'),
  'the Thistlegorm row keeps the id the app bundles');

select pg_temp.check(
  (select outline is not null and outline_area = 'Ras Mohammed National Park' and sources->>1 like 'https://www.openstreetmap.org/relation/%'
     from public.dive_sites where name = 'Ras Mohammed')
  and (select outline is null and pin_precision = 'site' and sources->>0 = 'pelagic:editor/2026-12-12'
     from public.dive_sites where name = 'Yellow Wall')
  and (select count(*) = 0 from public.dive_sites where outline_area is not null and outline is null),
  'a park border used as an outline names the park and credits OpenStreetMap; Yellow Wall has the confirmed spot');

select pg_temp.check(
  (select outline is not null and outline_area is null and sources->>0 = 'pelagic:editor/2026-12-13'
     from public.dive_sites where name = 'St Johns'),
  'an outline drawn around points Serge gave credits the team');

-- Signed out: approved sites only.
set local role anon;
select pg_temp.check((select count(*) = 195 from public.dive_sites), 'signed out, the starter sites are readable');
reset role;

-- Diver A submits a site; diver B cannot see it.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
insert into public.dive_sites (name, location, details) values ('Sample Reef (placeholder)', 'SRID=4326;POINT(123.25 9.5)',
  '{"summary": "Placeholder submission.", "access": ["boat"], "depthMinMeters": 5, "depthMaxMeters": 18}');
select pg_temp.check(
  (select details->>'summary' = 'Placeholder submission.' and status = 'pending'
     from public.dive_sites where name = 'Sample Reef (placeholder)'),
  'a diver submission carries the same details object as the starter sites');
select pg_temp.check((select count(*) = 196 from public.dive_sites), 'a submitter sees the starter sites and their own submission');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select pg_temp.check((select count(*) = 195 from public.dive_sites), 'another diver does not see a pending submission');
reset role;

-- A dive linked to a starter site keeps the link.
insert into public.dives (id, user_id, modified_at, payload) values (
  gen_random_uuid(), '00000000-0000-0000-0000-00000000000a', now(),
  '{"startTime": "2026-12-01T09:00:00Z", "location": {"siteName": "SS Thistlegorm", "siteID": "4f97dab6-e5c2-5f92-9e99-e7f011f31eb2"}}');
select pg_temp.check(
  (select site_id = '4f97dab6-e5c2-5f92-9e99-e7f011f31eb2' from public.dives where site_name = 'SS Thistlegorm'),
  'a dive at a starter site links to it');

rollback;
