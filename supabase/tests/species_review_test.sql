-- Checks the species review queue (20261212200000_species_review.sql):
-- only hand-entered names sent for review show up, never ones picked from
-- the species list or kept private, and divers can't read the queue.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/species_review_test.sql
--
-- Everything runs in one transaction that is rolled back.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com');

create or replace function pg_temp.check(ok boolean, rule text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAILED: %', rule; end if;
  raise notice 'ok: %', rule;
end; $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

insert into public.dives (id, modified_at, payload) values
  ('30000000-0000-0000-0000-000000000001', '2026-12-12T09:00:00.000Z',
   '{"id":"30000000-0000-0000-0000-000000000001","startTime":"2026-12-06T18:00:00Z",
     "location":{"siteName":"Sample Cove (placeholder)","countryCode":"US","coordinate":{"latitude":33.4,"longitude":-118.4}},
     "species":[
       {"id":"40000000-0000-0000-0000-000000000001","name":"Horn shark","speciesID":"worms:276694","submitForReview":false},
       {"id":"40000000-0000-0000-0000-000000000002","name":"Sample fish (placeholder)","count":2,"note":"Under a ledge","submitForReview":true},
       {"id":"40000000-0000-0000-0000-000000000003","name":"Private name (placeholder)","submitForReview":false},
       {"id":"40000000-0000-0000-0000-000000000004","name":"Old log name (placeholder)"}
     ]}'),
  ('30000000-0000-0000-0000-000000000002', '2026-12-12T09:00:00.000Z',
   '{"id":"30000000-0000-0000-0000-000000000002","startTime":"2026-12-07T18:00:00Z"}');

-- A diver's app can't read the queue.
select pg_temp.check(
  (select not has_table_privilege('authenticated', 'public.species_submission_queue', 'select')),
  'divers cannot read the species review queue');

reset role;

select pg_temp.check(
  (select count(*) = 1 from public.species_submission_queue),
  'only the hand-entered name sent for review is queued');

select pg_temp.check(
  (select name = 'Sample fish (placeholder)' and count = 2 and note = 'Under a ledge'
          and site_name = 'Sample Cove (placeholder)' and country_code = 'US'
          and round(latitude::numeric, 1) = 33.4
     from public.species_submission_queue),
  'queue row carries name, count, note and the dive''s place');

-- Deleting the dive takes it out of the queue.
update public.dives set deleted = true where id = '30000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select count(*) = 0 from public.species_submission_queue),
  'deleted dives drop out of the queue');

rollback;
