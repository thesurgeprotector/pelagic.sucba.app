-- Checks reviewing from the app (20261224000000_submission_reviews_in_app.sql):
-- only accounts in `reviewers` can see or decide submissions, a decision
-- needs the version the reviewer saw, and published sites reach everyone.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/submission_reviews_test.sql
--
-- Everything runs in one transaction that is rolled back.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com'),
  ('00000000-0000-0000-0000-00000000000c', 'reviewer@example.com');
insert into public.reviewers (user_id) values ('00000000-0000-0000-0000-00000000000c');

create or replace function pg_temp.check(ok boolean, rule text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAILED: %', rule; end if;
  raise notice 'ok: %', rule;
end; $$;

-- Runs a statement that must fail with the given error code.
create or replace function pg_temp.refused(statement text, code text, rule text) returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception when others then
    if sqlstate = code then raise notice 'ok: %', rule; return; end if;
    raise exception 'FAILED: % (got % %)', rule, sqlstate, sqlerrm;
  end;
  raise exception 'FAILED: % (it was allowed)', rule;
end; $$;

-- Diver A submits two sites and three sightings.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
insert into public.diver_sites (id, modified_at, payload) values
  ('20000000-0000-0000-0000-000000000001', '2026-12-20T09:00:00.000Z',
   '{"id":"20000000-0000-0000-0000-000000000001","name":"Sample Wall (placeholder)","types":["wall"],
     "location":{"siteName":"Sample Wall (placeholder)","countryCode":"PH","stateOrRegion":"Bohol","region":"Sample Island","coordinate":{"latitude":9.5,"longitude":123.25}},
     "details":{"summary":"Placeholder wall.","access":["boat"]},
     "submission":{"credit":{"name":"Diver A"},"submittedAt":"2026-12-20T09:00:00.000Z"}}'),
  ('20000000-0000-0000-0000-000000000002', '2026-12-20T10:00:00.000Z',
   '{"id":"20000000-0000-0000-0000-000000000002","name":"Sample Reef (placeholder)","types":["reef"],
     "location":{"siteName":"Sample Reef (placeholder)","countryCode":"PH","region":"Sample Island","coordinate":{"latitude":9.505,"longitude":123.25}},
     "details":{"summary":"Placeholder reef.","access":["shore"]},
     "submission":{"credit":{"anonymous":true},"submittedAt":"2026-12-20T10:00:00.000Z"}}');
insert into public.dives (id, modified_at, payload) values
  ('30000000-0000-0000-0000-000000000001', '2026-12-20T09:00:00.000Z',
   '{"id":"30000000-0000-0000-0000-000000000001","startTime":"2026-12-06T18:00:00Z",
     "location":{"siteName":"Sample Cove (placeholder)","countryCode":"US","coordinate":{"latitude":33.4,"longitude":-118.4}},
     "species":[
       {"id":"40000000-0000-0000-0000-000000000001","name":"Sample fish (placeholder)","count":2,"submitForReview":true},
       {"id":"40000000-0000-0000-0000-000000000002","name":"Sample slug (placeholder)","submitForReview":true},
       {"id":"not-a-uuid","name":"Odd row (placeholder)","count":"many","submitForReview":true}
     ]}'),
  ('30000000-0000-0000-0000-000000000002', '2026-12-20T09:00:00.000Z',
   '{"id":"30000000-0000-0000-0000-000000000002","startTime":"2026-12-06T18:00:00Z","species":"odd"}');

-- A diver who isn't a reviewer gets nothing.
select pg_temp.check(not public.is_reviewer(), 'a diver is not a reviewer');
select pg_temp.refused('select * from public.pending_site_submissions()', '42501', 'a diver cannot read the site queue');
select pg_temp.refused('select * from public.pending_species_sightings()', '42501', 'a diver cannot read the species queue');
select pg_temp.refused($$select public.decide_site_submission('20000000-0000-0000-0000-000000000001', true, null, now())$$, '42501', 'a diver cannot publish a site, even their own');
select pg_temp.refused($$select public.decide_species_sighting('30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', 'Sample fish (placeholder)', true)$$, '42501', 'a diver cannot decide a sighting');
select pg_temp.refused($$insert into public.reviewers (user_id) values ('00000000-0000-0000-0000-00000000000a')$$, '42501', 'a diver cannot make themselves a reviewer');
select pg_temp.refused('select * from public.reviewers', '42501', 'a diver cannot list reviewers');
select pg_temp.refused('select * from public.species_reviews', '42501', 'a diver cannot read species decisions');
select pg_temp.refused($$select public.review_site_submission('20000000-0000-0000-0000-000000000001', true)$$, '42501', 'the unchecked review function stays closed to the app');
reset role;
set local role anon;
select pg_temp.refused('select public.is_reviewer()', '42501', 'signed out cannot ask who reviews');
select pg_temp.refused('select * from public.pending_site_submissions()', '42501', 'signed out cannot read the site queue');
select pg_temp.check((select count(*) = 0 from public.community_sites), 'nothing is public before review');
reset role;

-- The reviewer.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select pg_temp.check(public.is_reviewer(), 'an account in reviewers is a reviewer');
select pg_temp.check((select count(*) = 0 from public.diver_sites) and (select count(*) = 0 from public.dives),
  'a reviewer still cannot read divers'' own tables');
select pg_temp.check(
  (select array_agg(payload ->> 'name') = array['Sample Wall (placeholder)', 'Sample Reef (placeholder)']
          and bool_and(not republishing and nearby = '[]'::jsonb) from public.pending_site_submissions()),
  'the reviewer sees pending sites, oldest first');

-- The version check.
select pg_temp.refused($$select public.decide_site_submission('20000000-0000-0000-0000-000000000001', true, null, '2026-01-01')$$, 'PT409',
  'a decision on an older version is refused');
select public.decide_site_submission(id, true, '  ', version) from public.pending_site_submissions()
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select count(*) = 1 and bool_and(payload ->> 'name' = 'Sample Reef (placeholder)'
          and nearby #>> '{0,name}' = 'Sample Wall (placeholder)' and (nearby #>> '{0,meters}')::numeric between 500 and 600)
     from public.pending_site_submissions()),
  'publishing takes it off the queue, and the next one shows it as a listed site nearby');
select pg_temp.refused($$select public.decide_site_submission('20000000-0000-0000-0000-000000000001', false, 'No', now())$$, 'PT409',
  'a site cannot be decided twice');
select public.decide_site_submission(id, false, 'Please move the pin.', version) from public.pending_site_submissions();
select pg_temp.check((select count(*) = 0 from public.pending_site_submissions()), 'declining empties the queue');

-- Species.
select pg_temp.check(
  (select count(*) = 2 and bool_and(site_name = 'Sample Cove (placeholder)') from public.pending_species_sightings()),
  'the reviewer sees hand-entered sightings, and odd rows don''t break the queue');
select public.decide_species_sighting('30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', 'Sample fish (placeholder)', true);
select pg_temp.refused($$select public.decide_species_sighting('30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', 'Sample fish (placeholder)', false)$$, 'PT409',
  'a sighting cannot be decided twice');
select pg_temp.refused($$select public.decide_species_sighting('30000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000002', 'Other name', true)$$, 'PT409',
  'a sighting renamed since it was loaded is refused');
select pg_temp.check(
  (select array_agg(name) = array['Sample slug (placeholder)'] from public.pending_species_sightings()),
  'a decided sighting leaves the queue');
reset role;
select pg_temp.check(
  (select accepted and reviewed_by = '00000000-0000-0000-0000-00000000000c' from public.species_reviews),
  'the decision records who made it');

-- What the divers get back.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select pg_temp.check(
  (select payload #>> '{submission,review,status}' = 'approved' and payload #> '{submission,review,note}' is null
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000001')
  and (select payload #>> '{submission,review,note}' = 'Please move the pin.'
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000002'),
  'both decisions go back to the diver');
update public.dives set modified_at = '2026-12-21T09:00:00.000Z',
  payload = jsonb_set(payload, '{species,0,name}', '"Renamed fish (placeholder)"')
  where id = '30000000-0000-0000-0000-000000000001';
reset role;
select pg_temp.check((select count(*) = 2 from public.species_submission_queue), 'a renamed sighting is queued again');

set local role anon;
select pg_temp.check(
  (select count(*) = 1 and bool_and(name = 'Sample Wall (placeholder)' and area = 'Sample Island' and state = 'Bohol'
          and country_code = 'PH' and latitude = 9.5 and longitude = 123.25 and pin = 'site' and types = array['wall']
          and credit ->> 'name' = 'Diver A' and details ->> 'summary' = 'Placeholder wall.')
     from public.community_sites),
  'signed out divers can download the published site, and no curated ones');
select pg_temp.refused('select submitted_by from public.community_sites', '42703', 'the public list never carries an account');
reset role;

rollback;
