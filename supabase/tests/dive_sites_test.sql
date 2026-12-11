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
  (select count(*) = 100 from public.dive_sites where status = 'approved'),
  'the 100 starter sites are seeded and approved');

select pg_temp.check(
  (select bool_and(jsonb_array_length(sources) > 0 and verified_on is not null and cardinality(site_types) > 0)
     from public.dive_sites where status = 'approved'),
  'every starter site has a source, a check date and a type');

select pg_temp.check(
  (select pin_precision = 'site' and country_code = 'EG' and 'wreck' = any(site_types)
     from public.dive_sites where id = '4f97dab6-e5c2-5f92-9e99-e7f011f31eb2'),
  'the Thistlegorm row keeps the id the app bundles');

-- Signed out: approved sites only.
set local role anon;
select pg_temp.check((select count(*) = 100 from public.dive_sites), 'signed out, the starter sites are readable');
reset role;

-- Diver A submits a site; diver B cannot see it.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
insert into public.dive_sites (name, location) values ('Sample Reef (placeholder)', 'SRID=4326;POINT(123.25 9.5)');
select pg_temp.check((select count(*) = 101 from public.dive_sites), 'a submitter sees the starter sites and their own submission');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select pg_temp.check((select count(*) = 100 from public.dive_sites), 'another diver does not see a pending submission');
reset role;

-- A dive linked to a starter site keeps the link.
insert into public.dives (id, user_id, modified_at, payload) values (
  gen_random_uuid(), '00000000-0000-0000-0000-00000000000a', now(),
  '{"startTime": "2026-12-01T09:00:00Z", "location": {"siteName": "SS Thistlegorm", "siteID": "4f97dab6-e5c2-5f92-9e99-e7f011f31eb2"}}');
select pg_temp.check(
  (select site_id = '4f97dab6-e5c2-5f92-9e99-e7f011f31eb2' from public.dives where site_name = 'SS Thistlegorm'),
  'a dive at a starter site links to it');

rollback;
