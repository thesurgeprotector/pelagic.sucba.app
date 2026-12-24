-- Checks planned dives (20261224100000_dive_plans.sql): private to the
-- diver, last write wins, deletes leave tombstones. Plain SQL:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/dive_plans_test.sql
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

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

insert into public.dive_plans (id, modified_at, payload) values
  ('40000000-0000-0000-0000-000000000001', '2026-12-24T09:00:00.000Z',
   '{"id":"40000000-0000-0000-0000-000000000001","startTime":"2026-12-26T19:00:00.000Z","maxDepthMeters":18,
     "location":{"siteName":"Sample Reef (placeholder)"}}');

select pg_temp.check(
  (select user_id = '00000000-0000-0000-0000-00000000000a' from public.dive_plans),
  'a plan belongs to the signed-in diver');

update public.dive_plans set modified_at = '2026-12-24T08:00:00.000Z', payload = payload || '{"notes":"older"}';
select pg_temp.check((select not payload ? 'notes' from public.dive_plans), 'an older write is ignored');

update public.dive_plans set modified_at = '2026-12-24T10:00:00.000Z', payload = payload || '{"notes":"newer"}';
select pg_temp.check((select payload ->> 'notes' = 'newer' from public.dive_plans), 'a newer write wins');

-- Another diver sees nothing, changes nothing, and can't plan for others.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select pg_temp.check((select count(*) = 0 from public.dive_plans), 'another diver cannot see my plans');
update public.dive_plans set modified_at = '2026-12-25T10:00:00.000Z', payload = '{"notes":"not mine"}';

do $$ begin
  insert into public.dive_plans (id, user_id, modified_at) values
    ('40000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-00000000000a', '2026-12-24T09:00:00.000Z');
  raise exception 'FAILED: a diver can add plans for someone else';
exception when insufficient_privilege then
  raise notice 'ok: a diver cannot add plans for someone else';
end $$;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select pg_temp.check((select payload ->> 'notes' = 'newer' from public.dive_plans), 'another diver cannot change my plans');

update public.dive_plans set modified_at = '2026-12-24T12:00:00.000Z', deleted = true;
select pg_temp.check((select deleted and payload = '{}'::jsonb from public.dive_plans), 'a delete leaves an empty tombstone');

do $$ begin
  delete from public.dive_plans;
  raise exception 'FAILED: the app can delete rows';
exception when insufficient_privilege then
  raise notice 'ok: rows are never deleted by the app';
end $$;

-- Signed out: nothing.
reset role;
set local role anon;
do $$ begin
  perform 1 from public.dive_plans;
  raise exception 'FAILED: signed-out visitors can read plans';
exception when insufficient_privilege then
  raise notice 'ok: signed-out visitors cannot read plans';
end $$;

rollback;
