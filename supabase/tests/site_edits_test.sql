-- Checks editing a submission during review and the diver's answer
-- (20270102100000_site_edits.sql).
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/site_edits_test.sql
--
-- Everything runs in one transaction that is rolled back, with stand-ins for
-- the Vault and pg_net. Needs a local database: don't run it on the live one.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'diver-b@example.com'),
  ('00000000-0000-0000-0000-00000000000c', 'reviewer@example.com');
insert into public.reviewers (user_id) values ('00000000-0000-0000-0000-00000000000c');
insert into vault.decrypted_secrets (name, decrypted_secret) values
  ('submission_alert_url', 'http://localhost/alert'), ('submission_alert_secret', 'test');

create or replace function pg_temp.check(ok boolean, rule text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAILED: %', rule; end if;
  raise notice 'ok: %', rule;
end; $$;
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
create or replace function pg_temp.become(who text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"00000000-0000-0000-0000-00000000000%s","role":"authenticated"}', who), true);
$$;
create or replace function pg_temp.submit(n int, sent text) returns void language sql as $$
  insert into public.diver_sites (id, modified_at, payload) values
    (('20000000-0000-0000-0000-00000000000' || n)::uuid, sent::timestamptz, jsonb_build_object(
      'id', '20000000-0000-0000-0000-00000000000' || n, 'name', 'Sample Wal (placeholder)',
      'location', '{"countryCode":"PH","region":"Sample Island","coordinate":{"latitude":9.5,"longitude":123.25}}'::jsonb,
      'types', '["wall"]'::jsonb, 'details', '{"summary":"Placeholder wall.","access":["boat"]}'::jsonb,
      'submission', jsonb_build_object('credit', '{"name":"Diver A"}'::jsonb, 'submittedAt', sent)))
  on conflict (id) do update set modified_at = excluded.modified_at, payload = excluded.payload;
$$;
-- A reviewer publishes site n with a new name and pin.
create or replace function pg_temp.publish(n int, edits jsonb) returns void language sql as $$
  select public.decide_site_submission(s.id, true, null, s.seen::timestamptz, '{}', edits)
  from (select (p ->> 'id')::uuid as id, v as seen from (select payload p, version v from public.pending_site_submissions()) q) s
  where s.id = ('20000000-0000-0000-0000-00000000000' || n)::uuid;
$$;

set local role authenticated;
select pg_temp.become('a');
select public.register_review_device('aaaaaaaa', 'sandbox');
select pg_temp.submit(1, '2026-12-20T09:00:00.000Z');
select pg_temp.submit(2, '2026-12-20T09:01:00.000Z');
select pg_temp.submit(3, '2026-12-20T09:02:00.000Z');
select pg_temp.become('c');
select public.register_review_device('cccccccc', 'sandbox');
select pg_temp.submit(4, '2026-12-20T09:03:00.000Z');

-- Publishing with edits.
select pg_temp.publish(1, '{"name":"Sample Wall (placeholder)","location":{"countryCode":"PH","region":"Sample Island","coordinate":{"latitude":9.6,"longitude":123.25}}}');
select pg_temp.publish(2, '{"name":"Sample Wall Two (placeholder)"}');
select pg_temp.publish(3, null);
select pg_temp.publish(4, '{"name":"Sample Wall Four (placeholder)"}');
reset role;
select pg_temp.check(
  (select name = 'Sample Wall (placeholder)' and round(extensions.st_y(location::extensions.geometry)::numeric, 3) = 9.6 and details ->> 'summary' = 'Placeholder wall.'
     from public.dive_sites where id = '20000000-0000-0000-0000-000000000001'),
  'edits are public at once, and the rest stays');
select pg_temp.check(
  (select payload ->> 'name' = 'Sample Wal (placeholder)' and submission_status = 'approved' from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'),
  'the diver''s own copy waits for their answer');
select pg_temp.check((select count(*) = 0 from public.site_edits where site_id = '20000000-0000-0000-0000-000000000003'), 'publishing without edits asks nobody');
select pg_temp.check(
  (select status = 'accepted' from public.site_edits where site_id = '20000000-0000-0000-0000-000000000004')
  and (select payload ->> 'name' = 'Sample Wall Four (placeholder)' from public.diver_sites where id = '20000000-0000-0000-0000-000000000004'),
  'a reviewer''s own site takes their edits without asking');
select pg_temp.check((select count(*) = 2 from net.calls where body ? 'edit'), 'the diver is told about each edited site');

create temp table mine as select id, site_id from public.site_edits;
grant select on mine to authenticated, service_role;
set local role service_role;
select pg_temp.check(
  (select count(*) = 1 and bool_and(event = 'edited' and token = 'aaaaaaaa' and site_name = 'Sample Wall (placeholder)' and waiting = 2)
     from public.site_edit_alert_targets((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), 'test')),
  'only the diver''s phone, with what waits for them');
select pg_temp.refused($$select * from public.site_edit_alert_targets('20000000-0000-0000-0000-000000000001', 'wrong')$$, '42501', 'a wrong secret gets nothing');
reset role;

-- The diver's list and answers.
set local role authenticated;
select pg_temp.become('b');
select pg_temp.check((select count(*) = 0 from public.my_site_edits()), 'another diver sees no edits');
select pg_temp.refused('select * from public.site_edits', '42501', 'the table cannot be read');
select pg_temp.refused($$select public.answer_site_edit((select id from mine limit 1), true)$$, 'PT409', 'another diver cannot answer');
select pg_temp.refused('select * from public.rejected_site_edits()', '42501', 'a diver cannot list rejected edits');
select pg_temp.refused($$select public.settle_site_edit((select id from mine limit 1), 'kept')$$, '42501', 'a diver cannot settle one');
select pg_temp.become('a');
select pg_temp.check(
  (select count(*) = 2 and bool_and(status = 'sent' and answer_by = created_at + interval '14 days' and original ->> 'name' = 'Sample Wal (placeholder)') from public.my_site_edits()),
  'the diver sees before and after, and until when to answer');
select public.answer_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000002'), true, null);
select public.answer_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), false, ' The pin was right. ');
select pg_temp.refused($$select public.answer_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000002'), false, 'No')$$, 'PT409', 'an answer is final');
reset role;
select pg_temp.check(
  (select payload ->> 'name' = 'Sample Wall Two (placeholder)' and submission_status = 'approved' from public.diver_sites where id = '20000000-0000-0000-0000-000000000002'),
  'accepting puts the edits on the diver''s copy');
select pg_temp.check((select name = 'Sample Wall (placeholder)' from public.dive_sites where id = '20000000-0000-0000-0000-000000000001'), 'rejecting undoes nothing');
set local role service_role;
select pg_temp.check(
  (select count(*) = 1 and bool_and(event = 'rejected' and token = 'cccccccc' and waiting = 1)
     from public.site_edit_alert_targets((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), 'test')),
  'a rejection tells the reviewers');
reset role;

-- The reviewer settles it.
set local role authenticated;
select pg_temp.become('c');
select pg_temp.check((select count(*) = 1 and bool_and(note = 'The pin was right.') from public.rejected_site_edits()), 'it comes back with the reason');
select pg_temp.refused($$select public.settle_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), 'nonsense')$$, '22023', 'only known decisions');
select public.settle_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), 'restored');
select pg_temp.refused($$select public.settle_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), 'kept')$$, 'PT409', 'it is settled once');
reset role;
select pg_temp.check(
  (select name = 'Sample Wal (placeholder)' and round(extensions.st_y(location::extensions.geometry)::numeric, 3) = 9.5 and credit ->> 'name' = 'Diver A'
     from public.dive_sites where id = '20000000-0000-0000-0000-000000000001'),
  'the diver''s version is public again');

-- Edited again, after another rejection.
update public.site_edits set status = 'rejected', outcome = null where site_id = '20000000-0000-0000-0000-000000000001';
update public.dive_sites set media = '[{"id":"m"}]' where id = '20000000-0000-0000-0000-000000000001';
set local role authenticated;
select public.settle_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), 'changed', '{"name":"Sample Wall Three (placeholder)"}');
select pg_temp.become('a');
select pg_temp.check(
  (select status = 'settled' and outcome = 'changed' and edited ->> 'name' = 'Sample Wall Three (placeholder)' from public.my_site_edits() where site_id = '20000000-0000-0000-0000-000000000001'),
  'the diver sees what was decided');
reset role;
select pg_temp.check(
  (select name = 'Sample Wall Three (placeholder)' and media = '[{"id":"m"}]' from public.dive_sites where id = '20000000-0000-0000-0000-000000000001'),
  'another change is public, and the photos stay');

-- No answer for 14 days.
update public.site_edits set status = 'sent', outcome = null, answered_at = null, created_at = now() - interval '14 days' where site_id = '20000000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.check((select status = 'accepted' from public.my_site_edits() where site_id = '20000000-0000-0000-0000-000000000001'), 'no answer for 14 days counts as accepted');
select pg_temp.refused($$select public.answer_site_edit((select id from mine where site_id = '20000000-0000-0000-0000-000000000001'), false, 'Late')$$, 'PT409', 'after that it is too late');
reset role;

rollback;
