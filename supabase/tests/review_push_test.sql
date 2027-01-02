-- Checks phone notifications to reviewers (20270102020000_review_push.sql and
-- 20270102040000_review_push_secret_fix.sql, 20270102050000_review_push_badge.sql):
-- only reviewers can register a phone, and only a new or repeated
-- submission calls the Edge Function.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/review_push_test.sql
--
-- Everything runs in one transaction that is rolled back, and the Vault and
-- pg_net are replaced by stand-ins in it, so no notification is sent. Needs
-- a local database: don't run it on the live one.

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
create or replace function pg_temp.submit(site_name text, sent text, edited text, review text default 'null') returns void language sql as $$
  insert into public.diver_sites (id, modified_at, payload) values
    ('20000000-0000-0000-0000-000000000001', edited::timestamptz, jsonb_build_object(
      'id', '20000000-0000-0000-0000-000000000001', 'name', site_name,
      'location', '{"countryCode":"PH","region":"Sample Island","coordinate":{"latitude":9.5,"longitude":123.25}}'::jsonb,
      'types', '["wall"]'::jsonb, 'details', '{"summary":"Placeholder wall.","access":["boat"]}'::jsonb)
      || case when sent is null then '{}'::jsonb else jsonb_build_object('submission', jsonb_build_object('submittedAt', sent, 'review', review::jsonb)) end)
  on conflict (id) do update set modified_at = excluded.modified_at, payload = excluded.payload;
$$;

-- Without setup, a submission still goes in.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select pg_temp.submit('Sample Wall (placeholder)', '2026-12-20T09:00:00.000Z', '2026-12-20T09:00:00.000Z');
reset role;
select pg_temp.check((select count(*) = 0 from net.calls), 'no setup, no call, and the submission is saved');
insert into vault.decrypted_secrets (name, decrypted_secret) values
  ('submission_alert_url', 'http://localhost/alert'), ('submission_alert_secret', 'test');

set local role authenticated;
select pg_temp.submit('Sample Wall, edited (placeholder)', '2026-12-20T09:00:00.000Z', '2026-12-20T10:00:00.000Z');
reset role;
select pg_temp.check((select count(*) = 0 from net.calls), 'editing a waiting site does not alert again');
set local role authenticated;
select pg_temp.submit('Sample Wall (placeholder)', null, '2026-12-20T11:00:00.000Z');
select pg_temp.submit('Sample Wall (placeholder)', '2026-12-20T12:00:00.000Z', '2026-12-20T12:00:00.000Z');
reset role;
select pg_temp.check((select count(*) = 1 and bool_and(headers ->> 'x-alert-secret' = 'test' and body ->> 'site' = '20000000-0000-0000-0000-000000000001') from net.calls), 'sending it again alerts once');

-- Registering a phone.
set local role authenticated;
select public.register_review_device('ddeeff00', 'sandbox'); -- A diver's phone: told about edits, never about submissions.
select pg_temp.refused('select * from public.review_devices', '42501', 'phones cannot be listed');
select pg_temp.refused($$select * from public.submission_alert_targets('20000000-0000-0000-0000-000000000001', 'test')$$, '42501', 'the app cannot ask whom to alert');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select public.register_review_device('aabbccdd', 'production');
select public.register_review_device('aabbccdd', 'sandbox');
reset role;
set local role service_role;
select pg_temp.check((select count(*) = 1 and bool_and(environment = 'sandbox' and site_name = 'Sample Wall (placeholder)' and waiting = 1) from public.submission_alert_targets('20000000-0000-0000-0000-000000000001', 'test')), 'a registered phone is told once, where it belongs');
select pg_temp.refused($$select * from public.submission_alert_targets('20000000-0000-0000-0000-000000000001', 'wrong')$$, '42501', 'a wrong secret gets nothing');
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select public.unregister_review_device('aabbccdd');
reset role;
select pg_temp.check((select count(*) = 2 from public.review_devices), 'another account cannot remove a phone');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select public.unregister_review_device('aabbccdd');
reset role;
select pg_temp.check((select count(*) = 1 from public.review_devices), 'signing out removes the phone');

-- Declined, then sent again.
select public.review_site_submission('20000000-0000-0000-0000-000000000001', false, 'Needs a pin');
select pg_temp.check((select count(*) = 1 from net.calls), 'a decision does not alert');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select pg_temp.submit('Sample Wall (placeholder)', '2026-12-21T09:00:00.000Z', '2027-01-20T09:00:00.000Z');
reset role;
select pg_temp.check((select count(*) = 2 from net.calls), 'a declined site sent again alerts');

-- Trouble sending never blocks a diver.
alter table net.calls rename to gone;
set local role authenticated;
select pg_temp.submit('Sample Wall (placeholder)', '2026-12-22T09:00:00.000Z', '2027-01-21T09:00:00.000Z');
reset role;
select pg_temp.check((select submitted_at = '2026-12-22T09:00:00Z' from public.diver_sites where id = '20000000-0000-0000-0000-000000000001'), 'a failed alert still saves the submission');

rollback;
