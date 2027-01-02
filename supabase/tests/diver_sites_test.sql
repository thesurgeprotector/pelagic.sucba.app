-- Checks divers' own sites and public submissions (20261212100000_diver_sites.sql):
-- sites are private, only the team reviews, publishing credits the diver
-- by name or anonymously, and the decision syncs back. Plain SQL:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/diver_sites_test.sql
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

-- Diver A adds two sites from the app: one private, one submitted with
-- their name, and tries to slip in an approval of their own.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

insert into public.diver_sites (id, modified_at, payload) values
  ('20000000-0000-0000-0000-000000000001', '2026-12-12T09:00:00.000Z',
   '{"id":"20000000-0000-0000-0000-000000000001","name":"House Reef (placeholder)",
     "location":{"siteName":"House Reef (placeholder)","countryCode":"PH","coordinate":{"latitude":9.51,"longitude":123.26}}}'),
  ('20000000-0000-0000-0000-000000000002', '2026-12-12T09:00:00.000Z',
   '{"id":"20000000-0000-0000-0000-000000000002","name":"Sample Wall (placeholder)","types":["wall","reef"],
     "location":{"siteName":"Sample Wall (placeholder)","countryCode":"ph","stateOrRegion":"Bohol","region":"Sample Island",
                 "coordinate":{"latitude":9.5,"longitude":123.25}},
     "details":{"summary":"Placeholder wall.","depthMinMeters":5,"depthMaxMeters":30,"access":["boat"]},
     "submission":{"credit":{"name":"Diver A"},"submittedAt":"2026-12-12T09:00:00.000Z",
                   "review":{"status":"approved"}}}');

select pg_temp.check(
  (select submission_status is null and country_code = 'PH' and location is not null
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'a private site has no submission, and gets its country and location columns');

select pg_temp.check(
  (select submission_status = 'pending' and payload #> '{submission,review}' = 'null'::jsonb
          and submitted_at = '2026-12-12T09:00:00Z' and country_code = 'PH'
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000002'),
  'a diver cannot approve their own submission: it arrives pending');

select pg_temp.check(
  (select count(*) = 0 from public.dive_sites where id = '20000000-0000-0000-0000-000000000002'),
  'nothing is public before review');

-- Diver B sees none of it and cannot run the review.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select pg_temp.check((select count(*) = 0 from public.diver_sites), 'another diver cannot see my sites or submissions');

do $$ begin
  perform public.review_site_submission('20000000-0000-0000-0000-000000000002', true);
  raise exception 'FAILED: the app can run reviews';
exception when insufficient_privilege then
  raise notice 'ok: the app cannot run reviews';
end $$;

do $$ begin
  perform 1 from public.site_submission_queue;
  raise exception 'FAILED: the app can read the review queue';
exception when insufficient_privilege then
  raise notice 'ok: the app cannot read the review queue';
end $$;

-- Signed out, nothing.
reset role;
set local role anon;
do $$ begin
  perform 1 from public.diver_sites;
  raise exception 'FAILED: signed out can read diver sites';
exception when insufficient_privilege then
  raise notice 'ok: signed out cannot read diver sites';
end $$;
reset role;

-- The team (project owner) sees the queue and publishes.
select pg_temp.check(
  (select count(*) = 1 and bool_and(credit_line = 'Submitted by Diver A' and latitude = 9.5 and longitude = 123.25)
     from public.site_submission_queue),
  'the queue lists the pending submission with its credit and pin');

select public.review_site_submission('20000000-0000-0000-0000-000000000002', true);

select pg_temp.check(
  (select status = 'approved' and credit = '{"name":"Diver A"}'::jsonb
          and submitted_by = '00000000-0000-0000-0000-00000000000a'
          and site_types = array['wall', 'reef'] and max_depth_m = 30 and state_region = 'Bohol' and region = 'Sample Island'
          and details ->> 'summary' = 'Placeholder wall.' and pin_precision = 'site'
          and sources ->> 0 like 'pelagic:diver/%'
     from public.dive_sites where id = '20000000-0000-0000-0000-000000000002'),
  'publishing copies the site, its details and the name credit to the public list, with the same id');

select pg_temp.check(
  (select submission_status = 'approved' and payload #>> '{submission,review,status}' = 'approved'
          and lower(payload #>> '{submission,review,publishedSiteID}') = '20000000-0000-0000-0000-000000000002'
          and payload #>> '{submission,review,reviewedAt}' like '____-__-__T__:__:__.___Z'
          and modified_at > '2026-12-12T09:00:00Z'
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000002'),
  'the decision goes back to the diver''s site, newer than their copy, so it syncs down');

select pg_temp.check((select count(*) = 0 from public.site_submission_queue), 'a published site leaves the queue');

-- Signed out divers see it, with the credit.
set local role anon;
select pg_temp.check(
  (select credit ->> 'name' = 'Diver A' from public.dive_sites where id = '20000000-0000-0000-0000-000000000002'),
  'the published site and its credit are public');
reset role;

-- Edits after a review need a later time than the review's (the real clock),
-- so they are dated far ahead.
-- Diver A tries to withdraw it and change the credit: a published site stays.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
update public.diver_sites set modified_at = '2099-12-13T09:00:00.000Z',
  payload = payload - 'submission' || '{"name":"Renamed (placeholder)"}'
  where id = '20000000-0000-0000-0000-000000000002';
select pg_temp.check(
  (select submission_status = 'approved' and name = 'Renamed (placeholder)' and payload #>> '{submission,credit,name}' = 'Diver A'
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000002'),
  'a published site cannot be withdrawn from the app; the diver''s own copy still takes edits');

-- An anonymous submission, declined, then resubmitted.
update public.diver_sites set modified_at = '2099-12-13T09:00:00.000Z',
  payload = payload || '{"submission":{"credit":{"anonymous":true},"submittedAt":"2099-12-13T09:00:00.000Z"}}'
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select submission_status is null and payload #>> '{submission,submittedAt}' is not null from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'a submission without the required information does not wait for review');
update public.diver_sites set modified_at = '2099-12-13T09:30:00.000Z',
  payload = jsonb_set(payload, '{location,region}', '"Sample Island"')
    || '{"types":["reef"],"details":{"summary":"Placeholder reef.","access":["shore"]}}'
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select submission_status = 'pending' from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'completing it sends it');
update public.diver_sites set modified_at = '2099-12-13T09:40:00.000Z', payload = payload - 'types'
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select submission_status = 'pending' from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'one already waiting stays in the queue');
update public.diver_sites set modified_at = '2099-12-13T09:50:00.000Z', payload = payload || '{"types":["reef"]}'
  where id = '20000000-0000-0000-0000-000000000001';
reset role;

select public.review_site_submission('20000000-0000-0000-0000-000000000001', false, 'Please move the pin onto the reef.');
select pg_temp.check(
  (select submission_status = 'rejected' and payload #>> '{submission,review,note}' = 'Please move the pin onto the reef.'
          and payload #> '{submission,review,publishedSiteID}' is null
     from public.diver_sites where id = '20000000-0000-0000-0000-000000000001')
  and (select count(*) = 0 from public.dive_sites where id = '20000000-0000-0000-0000-000000000001'),
  'declining writes the note back and publishes nothing');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
-- An edit to the same submission keeps the team's decision...
update public.diver_sites set modified_at = '2099-12-14T09:00:00.000Z',
  payload = jsonb_set(payload, '{submission,review}', 'null')
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select submission_status = 'rejected' from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'clearing the review without resubmitting changes nothing');
-- ...and a resubmission (new submittedAt) waits for review again.
update public.diver_sites set modified_at = '2099-12-14T10:00:00.000Z',
  payload = jsonb_set(payload, '{submission}', '{"credit":{"anonymous":true},"submittedAt":"2099-12-14T10:00:00.000Z","review":{"status":"approved"}}')
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(
  (select submission_status = 'pending' from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'a resubmission waits for review again');
reset role;

select public.review_site_submission('20000000-0000-0000-0000-000000000001', true);
select pg_temp.check(
  (select credit = '{"anonymous":true}'::jsonb and submitted_by is null
     from public.dive_sites where id = '20000000-0000-0000-0000-000000000001'),
  'an anonymous credit leaves no account on the public site');

-- A dive at the diver's site links to the public site once it is published.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
insert into public.dives (id, modified_at, payload) values ('10000000-0000-0000-0000-0000000000d1', '2099-12-14T11:00:00.000Z',
  '{"id":"10000000-0000-0000-0000-0000000000d1","startTime":"2026-12-10T01:00:00.000Z",
    "location":{"siteName":"Sample Wall (placeholder)","siteID":"20000000-0000-0000-0000-000000000002"}}');
select pg_temp.check(
  (select site_id = '20000000-0000-0000-0000-000000000002' from public.dives where id = '10000000-0000-0000-0000-0000000000d1'),
  'a dive at my site links to its public page');
reset role;

rollback;
