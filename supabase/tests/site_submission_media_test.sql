-- Checks photos and videos on submitted sites
-- (20261231220000_site_submission_media.sql): who can add, read and remove
-- files, and that only permitted files the reviewer saw are published.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/site_submission_media_test.sql
--
-- Everything runs in one transaction that is rolled back. Files are rows in
-- storage.objects; the storage server fills owner_id, so the test does.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'diver-b@example.com'),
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
create or replace function pg_temp.sign_in(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.files() returns bigint language sql as $$
  select count(*) from storage.objects where bucket_id = 'site-media';
$$;
create or replace function pg_temp.add(path text, owner text) returns void language sql as $$
  insert into storage.objects (id, bucket_id, name, owner_id, created_at) values (gen_random_uuid(), 'site-media', path, owner, clock_timestamp());
$$;

-- Diver A sends files, then the site that lists them.
set local role authenticated;
select pg_temp.sign_in('00000000-0000-0000-0000-00000000000a');
select pg_temp.add('20000000-0000-0000-0000-000000000001/50000000-0000-0000-0000-000000000001' || s, '00000000-0000-0000-0000-00000000000a') from unnest(array['.jpg', '-thumb.jpg']) s;
select pg_temp.add('20000000-0000-0000-0000-000000000001/50000000-0000-0000-0000-000000000002' || s, '00000000-0000-0000-0000-00000000000a') from unnest(array['.mp4', '-thumb.jpg']) s;
select pg_temp.add('20000000-0000-0000-0000-000000000001/50000000-0000-0000-0000-000000000003' || s, '00000000-0000-0000-0000-00000000000a') from unnest(array['.jpg', '-thumb.jpg']) s;
select pg_temp.refused($$select pg_temp.add('notes.txt', '00000000-0000-0000-0000-00000000000a')$$, '42501', 'only our own paths can be added');
insert into public.diver_sites (id, modified_at, payload) values
  ('20000000-0000-0000-0000-000000000001', '2026-12-31T09:00:00.000Z',
   '{"id":"20000000-0000-0000-0000-000000000001","name":"Sample Wall (placeholder)","types":["wall"],
     "location":{"countryCode":"PH","region":"Sample Island","coordinate":{"latitude":9.5,"longitude":123.25}},
     "details":{"summary":"Placeholder wall.","access":["boat"]},
     "media":[{"id":"50000000-0000-0000-0000-000000000001","kind":"photo"},
              {"id":"50000000-0000-0000-0000-000000000002","kind":"video","durationSeconds":12},
              {"id":"50000000-0000-0000-0000-000000000003","kind":"photo"},
              {"id":"50000000-0000-0000-0000-000000000004","kind":"photo"},
              {"id":"odd","kind":"photo"}],
     "submission":{"credit":{"anonymous":true},"submittedAt":"2026-12-31T09:00:00.000Z","mediaPermissionAt":"2026-12-31T08:59:00.000Z"}}'),
  ('20000000-0000-0000-0000-000000000002', '2026-12-31T10:00:00.000Z',
   '{"id":"20000000-0000-0000-0000-000000000002","name":"Sample Reef (placeholder)","types":["reef"],
     "location":{"countryCode":"PH","region":"Sample Island","coordinate":{"latitude":9.9,"longitude":123.25}},
     "details":{"summary":"Placeholder reef.","access":["boat"]},
     "media":[{"id":"50000000-0000-0000-0000-000000000005","kind":"photo"}],
     "submission":{"credit":{"anonymous":true},"submittedAt":"2026-12-31T10:00:00.000Z"}}');
-- Too late: this file was not there when the site was sent.
select pg_temp.add('20000000-0000-0000-0000-000000000001/50000000-0000-0000-0000-000000000004' || s, '00000000-0000-0000-0000-00000000000a') from unnest(array['.jpg', '-thumb.jpg']) s;
select pg_temp.check(pg_temp.files() = 8, 'a diver reads their own files');
update storage.objects set name = '20000000-0000-0000-0000-000000000001/60000000-0000-0000-0000-000000000001.jpg' where bucket_id = 'site-media';
select pg_temp.check((select count(*) = 0 from storage.objects where name like '%/6%'), 'a file never changes once it is sent');

-- Another diver, and signed out.
select pg_temp.sign_in('00000000-0000-0000-0000-00000000000b');
select pg_temp.check(pg_temp.files() = 0, 'another diver sees no unpublished files');
select pg_temp.refused($$select pg_temp.add('20000000-0000-0000-0000-000000000001/50000000-0000-0000-0000-000000000009.jpg', '00000000-0000-0000-0000-00000000000b')$$,
  '42501', 'nobody adds files to another diver''s site');
delete from storage.objects where bucket_id = 'site-media';
reset role;
select pg_temp.check(pg_temp.files() = 8, 'nobody removes another diver''s files');
set local role anon;
select pg_temp.check(pg_temp.files() = 0, 'signed out sees no unpublished files');
select pg_temp.refused($$select pg_temp.add('20000000-0000-0000-0000-000000000008/50000000-0000-0000-0000-000000000009.jpg', null)$$,
  '42501', 'signed out cannot add files');
reset role;

-- The reviewer.
set local role authenticated;
select pg_temp.sign_in('00000000-0000-0000-0000-00000000000c');
select pg_temp.check(pg_temp.files() = 8, 'a reviewer reads the files of waiting sites');
select pg_temp.check(
  (select array_agg(right(m ->> 'id', 1)) = array['1', '2', '3'] from public.pending_site_submissions() p, jsonb_array_elements(p.payload -> 'media') m
    where p.id = '20000000-0000-0000-0000-000000000001'),
  'the queue lists the files that arrived with the site, not later or odd ones');
select pg_temp.check(
  (select payload -> 'media' = '[]'::jsonb from public.pending_site_submissions() where id = '20000000-0000-0000-0000-000000000002'),
  'media without the owner''s permission is left out');
select public.decide_site_submission(id, true, null, version, array['50000000-0000-0000-0000-000000000003']::uuid[]) from public.pending_site_submissions()
  where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.check(pg_temp.files() = 4, 'after the decision a reviewer sees only the public files');
reset role;

-- Everyone.
set local role anon;
select pg_temp.check(pg_temp.files() = 4, 'signed out reads the published files, not the one left out');
select pg_temp.check(
  (select jsonb_array_length(media) = 2 and media #>> '{1,durationSeconds}' = '12' from public.community_sites),
  'the public list carries the published media');
reset role;

-- The diver, after publishing.
set local role authenticated;
select pg_temp.sign_in('00000000-0000-0000-0000-00000000000a');
select pg_temp.refused($$select pg_temp.add('20000000-0000-0000-0000-000000000001/50000000-0000-0000-0000-000000000009.jpg', '00000000-0000-0000-0000-00000000000a')$$,
  '42501', 'nothing is added to a published site');
delete from storage.objects where bucket_id = 'site-media';
select pg_temp.check(pg_temp.files() = 4, 'a diver can remove their files, except published ones');
select pg_temp.refused($$select public.site_submission_media(s) from public.diver_sites s$$, '42501', 'the media check is not open to the app');

rollback;
