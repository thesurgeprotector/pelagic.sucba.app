-- Checks the sync rules and Row Level Security in the initial schema.
-- Plain SQL, so any Postgres with the migrations applied can run it:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/sync_rules_test.sql
--
-- Everything runs in one transaction that is rolled back. A failed check
-- raises an exception naming the rule.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'diver-b@example.com');

create or replace function pg_temp.check(ok boolean, rule text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAILED: %', rule; end if;
  raise notice 'ok: %', rule;
end; $$;

-- Act as diver A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

insert into public.dives (id, modified_at, payload) values (
  '10000000-0000-0000-0000-000000000001',
  '2026-03-14T09:00:00.000Z',
  '{"id":"10000000-0000-0000-0000-000000000001","startTime":"2026-03-14T01:41:07.250Z","manualNumber":12,
    "location":{"siteName":"Sample Reef (placeholder)","countryCode":"ph","coordinate":{"latitude":9.5,"longitude":123.25}},
    "details":{"maxDepthMeters":18.4,"durationSeconds":2700}}'
);

select pg_temp.check(
  (select user_id = '00000000-0000-0000-0000-00000000000a' from public.dives where id = '10000000-0000-0000-0000-000000000001'),
  'owner defaults to the signed-in user');

select pg_temp.check(
  (select start_time = '2026-03-14T01:41:07.250Z'::timestamptz and manual_number = 12 and site_name = 'Sample Reef (placeholder)'
          and country_code = 'PH' and max_depth_m = 18.4 and duration_s = 2700
          and abs(extensions.st_y(location::extensions.geometry) - 9.5) < 1e-9
          and abs(extensions.st_x(location::extensions.geometry) - 123.25) < 1e-9
   from public.dives where id = '10000000-0000-0000-0000-000000000001'),
  'query columns are copied from the payload');

-- Last write wins on modified_at.
update public.dives set modified_at = '2026-03-14T08:00:00.000Z', payload = payload || '{"title":"older"}'
 where id = '10000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select modified_at = '2026-03-14T09:00:00.000Z' and not payload ? 'title' from public.dives where id = '10000000-0000-0000-0000-000000000001'),
  'an older write is ignored');

update public.dives set modified_at = '2026-03-14T10:00:00.000Z', payload = payload || '{"title":"newer"}'
 where id = '10000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select payload ->> 'title' = 'newer' from public.dives where id = '10000000-0000-0000-0000-000000000001'),
  'a newer write wins');

-- Upsert, the way clients push.
insert into public.dives (id, modified_at, payload) values
  ('10000000-0000-0000-0000-000000000001', '2026-03-14T11:00:00.000Z', '{"startTime":"2026-03-14T01:41:07.250Z","title":"upserted"}')
on conflict (id) do update set modified_at = excluded.modified_at, deleted = excluded.deleted, payload = excluded.payload;
select pg_temp.check(
  (select payload ->> 'title' = 'upserted' from public.dives where id = '10000000-0000-0000-0000-000000000001'),
  'upsert updates an existing row');

-- Tombstones clear the payload and keep the row.
update public.dives set modified_at = '2026-03-14T12:00:00.000Z', deleted = true where id = '10000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select deleted and payload = '{}'::jsonb and start_time is null from public.dives where id = '10000000-0000-0000-0000-000000000001'),
  'a delete leaves an empty tombstone');

-- Bad payload values never block a save.
insert into public.dives (id, modified_at, payload) values (
  '10000000-0000-0000-0000-000000000002', '2026-03-14T09:00:00.000Z',
  '{"startTime":"not a date","location":{"siteID":"not a uuid","coordinate":{"latitude":200,"longitude":0}}}');
select pg_temp.check(
  (select start_time is null and location is null and site_id is null from public.dives where id = '10000000-0000-0000-0000-000000000002'),
  'unreadable payload fields become null');

insert into public.gear_items (id, modified_at, payload) values
  ('20000000-0000-0000-0000-000000000001', '2026-03-14T09:00:00.000Z', '{"kind":"regulator","name":"Sample Regulator (placeholder)"}');
select pg_temp.check(
  (select kind = 'regulator' and name = 'Sample Regulator (placeholder)' from public.gear_items),
  'gear kind and name are copied from the payload');

insert into public.profiles (id, modified_at, payload) values
  ('00000000-0000-0000-0000-00000000000a', '2026-03-14T09:00:00.000Z', '{"name":"Diver A","hasPhoto":false,"certifications":[]}');
select pg_temp.check((select display_name = 'Diver A' from public.profiles), 'profile name is copied from the payload');

-- One profile per user: diver A cannot create diver B's.
do $$ begin
  insert into public.profiles (id, modified_at, payload) values ('00000000-0000-0000-0000-00000000000b', now(), '{}');
  raise exception 'FAILED: a diver cannot create another diver''s profile';
exception when insufficient_privilege or check_violation then raise notice 'ok: a diver cannot create another diver''s profile';
end $$;

-- Storage folders.
insert into storage.objects (bucket_id, name) values ('dive-photos', '00000000-0000-0000-0000-00000000000a/30000000-0000-0000-0000-000000000001');
do $$ begin
  insert into storage.objects (bucket_id, name) values ('dive-photos', '00000000-0000-0000-0000-00000000000b/x');
  raise exception 'FAILED: a diver cannot upload into another diver''s folder';
exception when insufficient_privilege then raise notice 'ok: a diver cannot upload into another diver''s folder';
end $$;

-- Sites: submissions start pending.
do $$ begin
  insert into public.dive_sites (name, location, status) values ('Sample Site (placeholder)', 'SRID=4326;POINT(0 0)', 'approved');
  raise exception 'FAILED: a diver cannot approve their own site';
exception when insufficient_privilege then raise notice 'ok: a diver cannot approve their own site';
end $$;
insert into public.dive_sites (name, location) values ('Sample Site (placeholder)', 'SRID=4326;POINT(123.25 9.5)');

-- Act as diver B: sees none of A's rows.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);

select pg_temp.check((select count(*) = 0 from public.dives), 'a diver cannot read another diver''s dives');
select pg_temp.check((select count(*) = 0 from public.gear_items), 'a diver cannot read another diver''s gear');
select pg_temp.check((select count(*) = 0 from public.profiles), 'a diver cannot read another diver''s profile');
select pg_temp.check((select count(*) = 0 from storage.objects), 'a diver cannot see another diver''s files');
select pg_temp.check((select count(*) = 0 from public.dive_sites where status <> 'approved'), 'pending sites are private to the submitter');

update public.dives set payload = '{"title":"hijack"}', modified_at = '2030-01-01T00:00:00Z' where id = '10000000-0000-0000-0000-000000000002';
do $$ begin
  insert into public.dives (id, modified_at, payload) values ('10000000-0000-0000-0000-000000000002', '2030-01-01T00:00:00Z', '{}')
  on conflict (id) do update set payload = excluded.payload, modified_at = excluded.modified_at;
  raise exception 'FAILED: a diver cannot overwrite another diver''s dive by id';
exception when insufficient_privilege then raise notice 'ok: a diver cannot overwrite another diver''s dive by id';
end $$;

reset role;
select pg_temp.check(
  (select payload ->> 'title' is distinct from 'hijack' from public.dives where id = '10000000-0000-0000-0000-000000000002'),
  'another diver''s update changes nothing');

rollback;
