-- Photos and videos on submitted dive sites (Serge, 2026-12-31).
--
-- A diver can add photos and videos to a site they submit, after confirming
-- they own them and that the app may show them
-- (`submission.mediaPermissionAt` in the payload). The payload lists them:
--   media: [{ id, kind: "photo" | "video", pixelWidth, pixelHeight,
--             durationSeconds, addedAt }]
-- The files are in the private bucket `site-media`:
--   <site id>/<media id>.jpg          photo, no metadata, 2560 px at most
--   <site id>/<media id>.mp4          video, no metadata, 60 s at most
--   <site id>/<media id>-thumb.jpg    640 px still for either
-- (ids in lower case). The path has no account id, so an anonymous
-- submission stays anonymous. Files are uploaded before the site's row and
-- can't be replaced, so what is published is what the reviewer saw.
--
-- Who reads a file: the diver who sent it; reviewers, while the submission
-- waits; everyone, signed in or not, once it is on the public page
-- (`dive_sites.media`).

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('site-media', 'site-media', false, 52428800, array['image/jpeg', 'video/mp4'])
on conflict (id) do nothing;

alter table public.dive_sites
  add column media jsonb not null default '[]'::jsonb check (jsonb_typeof(media) = 'array');
comment on column public.dive_sites.media is 'Published photos and videos (PelagicKit SiteMedia); files in the site-media bucket.';

-- The site id in a file's path, or null when the path isn't one of ours.
create or replace function public.site_media_site(object_name text)
returns uuid
language sql
immutable
set search_path = ''
as $$
  select case when object_name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}([.]jpg|[.]mp4|-thumb[.]jpg)$'
    then split_part(object_name, '/', 1)::uuid end;
$$;

-- Whether the file is on a public site page.
create or replace function public.site_media_is_public(object_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.dive_sites d, jsonb_array_elements(d.media) as m(value)
    where d.id = public.site_media_site(object_name) and d.status = 'approved'
      and lower(m.value ->> 'id') = left(split_part(object_name, '/', 2), 36));
$$;

-- Whether the signed-in diver may add this file: a well-formed path, not
-- under another diver's site, and not under a published one.
create or replace function public.site_media_can_add(object_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and public.site_media_site(object_name) is not null
    and not exists (select 1 from public.diver_sites s
                    where s.id = public.site_media_site(object_name) and s.user_id <> (select auth.uid()))
    and not exists (select 1 from public.dive_sites d where d.id = public.site_media_site(object_name));
$$;

-- Whether the signed-in account is a reviewer and the file's site is waiting.
create or replace function public.site_media_in_review(object_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_reviewer() and exists (
    select 1 from public.diver_sites s
    where s.id = public.site_media_site(object_name) and s.submission_status = 'pending' and not s.deleted);
$$;

create policy "site media: read public" on storage.objects for select to anon, authenticated
  using (bucket_id = 'site-media' and public.site_media_is_public(name));
create policy "site media: read own" on storage.objects for select to authenticated
  using (bucket_id = 'site-media' and owner_id = (select auth.uid())::text);
create policy "site media: read to review" on storage.objects for select to authenticated
  using (bucket_id = 'site-media' and public.site_media_in_review(name));
create policy "site media: add" on storage.objects for insert to authenticated
  with check (bucket_id = 'site-media' and public.site_media_can_add(name));
-- No update policy: a file never changes once it is sent.
create policy "site media: remove own" on storage.objects for delete to authenticated
  using (bucket_id = 'site-media' and owner_id = (select auth.uid())::text and not public.site_media_is_public(name));

-- The media of a submission that can be shown: the diver gave permission,
-- and both files arrived before the row did (a file deleted and sent again
-- later doesn't count). Odd entries are left out.
create or replace function public.site_submission_media(s public.diver_sites)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(m.value order by m.ordinality), '[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(s.payload -> 'media') = 'array' then s.payload -> 'media' else '[]'::jsonb end)
    with ordinality as m(value, ordinality)
  where public.payload_timestamp(s.payload #>> '{submission,mediaPermissionAt}') is not null
    and m.value ->> 'id' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
    and m.value ->> 'kind' in ('photo', 'video')
    and 2 = (
      select count(*) from storage.objects o
      where o.bucket_id = 'site-media' and o.owner_id = s.user_id::text and o.created_at <= s.updated_at
        and o.name in (
          lower(s.id::text || '/' || (m.value ->> 'id')) || case m.value ->> 'kind' when 'video' then '.mp4' else '.jpg' end,
          lower(s.id::text || '/' || (m.value ->> 'id')) || '-thumb.jpg'));
$$;

-- Publishing now copies the media. `excluded_media` holds ids the reviewer
-- left out. Otherwise as in 20261212100000_diver_sites.sql.
drop function public.review_site_submission(uuid, boolean, text);
create or replace function public.review_site_submission(submission_id uuid, approve boolean, note text default null, excluded_media uuid[] default '{}')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.diver_sites;
  review jsonb;
  credit jsonb;
  details jsonb;
  media jsonb;
begin
  select * into s from public.diver_sites where id = submission_id and not deleted for update;
  if not found then
    raise exception 'No site %', submission_id;
  end if;
  if s.submission_status is null then
    raise exception 'Site % was not submitted (or was withdrawn)', submission_id;
  end if;

  if approve then
    if s.name is null or s.location is null or s.country_code !~ '^[A-Z]{2}$' then
      raise exception 'Site % needs a name, a pin and a country to publish', submission_id;
    end if;
    credit := case when nullif(trim(s.payload #>> '{submission,credit,name}'), '') is not null
      then jsonb_build_object('name', trim(s.payload #>> '{submission,credit,name}'))
      else jsonb_build_object('anonymous', true) end;
    details := case when jsonb_typeof(s.payload -> 'details') = 'object' then s.payload -> 'details' end;
    -- Only files the diver may share, that arrived before the version under
    -- review, and that the reviewer didn't leave out.
    select coalesce(jsonb_agg(m.value order by m.ordinality), '[]'::jsonb) into media
      from jsonb_array_elements(public.site_submission_media(s)) with ordinality as m(value, ordinality)
     where not ((m.value ->> 'id')::uuid = any (coalesce(excluded_media, '{}')));
    insert into public.dive_sites as d (
      id, name, location, country_code, region, state_region, max_depth_m, description,
      status, submitted_by, pin_precision, site_types, details, sources, verified_on, credit, media)
    values (
      s.id, s.name, s.location, s.country_code,
      nullif(s.payload #>> '{location,region}', ''),
      nullif(s.payload #>> '{location,stateOrRegion}', ''),
      public.payload_number(details ->> 'depthMaxMeters'),
      nullif(details ->> 'summary', ''),
      'approved',
      -- An anonymous credit leaves no account on the public row.
      case when credit ? 'name' then s.user_id end,
      'site',
      coalesce(array(select jsonb_array_elements_text(case when jsonb_typeof(s.payload -> 'types') = 'array' then s.payload -> 'types' else '[]'::jsonb end)), '{}'),
      details,
      jsonb_build_array('pelagic:diver/' || to_char(now() at time zone 'utc', 'YYYY-MM-DD')),
      (now() at time zone 'utc')::date,
      credit,
      media)
    on conflict (id) do update set
      name = excluded.name, location = excluded.location, country_code = excluded.country_code,
      region = excluded.region, state_region = excluded.state_region, max_depth_m = excluded.max_depth_m,
      description = excluded.description, status = 'approved', submitted_by = excluded.submitted_by,
      site_types = excluded.site_types, details = excluded.details, verified_on = excluded.verified_on,
      credit = excluded.credit, media = excluded.media, updated_at = now();
  end if;

  review := jsonb_build_object(
    'status', case when approve then 'approved' else 'rejected' end,
    'note', note,
    'reviewedAt', to_char(clock_timestamp() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'publishedSiteID', case when approve then upper(s.id::text) end);
  update public.diver_sites
     set payload = jsonb_set(payload, '{submission,review}', jsonb_strip_nulls(review)),
         modified_at = greatest(clock_timestamp(), modified_at + interval '1 millisecond')
   where id = s.id;
end;
$$;


drop function public.decide_site_submission(uuid, boolean, text, timestamptz);
create or replace function public.decide_site_submission(submission_id uuid, approve boolean, note text, seen_version timestamptz, excluded_media uuid[] default '{}')
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.require_reviewer();
  perform 1 from public.diver_sites s
    where s.id = submission_id and not s.deleted
      and s.submission_status = 'pending' and s.updated_at = seen_version
    for update;
  if not found then
    raise exception 'This submission changed or was already reviewed' using errcode = 'PT409';
  end if;
  perform public.review_site_submission(submission_id, approve, nullif(trim(note), ''), excluded_media);
end;
$$;

-- As before, with `payload.media` cut to what can be shown and published.
create or replace function public.pending_site_submissions()
returns table (id uuid, payload jsonb, submitted_at timestamptz, version timestamptz, republishing boolean, nearby jsonb)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.require_reviewer();
  return query
    select s.id, jsonb_set(s.payload, '{media}', public.site_submission_media(s)), s.submitted_at, s.updated_at,
      exists (select 1 from public.dive_sites d where d.id = s.id),
      coalesce((
        select jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name, 'meters', round(n.meters)) order by n.meters)
        from (
          select d.id, d.name, extensions.st_distance(d.location, s.location) as meters
          from public.dive_sites d
          where d.id <> s.id and d.status = 'approved' and extensions.st_dwithin(d.location, s.location, 2000)
        ) n), '[]'::jsonb)
    from public.diver_sites s
    where s.submission_status = 'pending' and not s.deleted
    order by s.submitted_at, s.id
    limit 200;
end;
$$;

-- Supabase grants new functions to anon and authenticated by default.
revoke all on function public.review_site_submission(uuid, boolean, text, uuid[]) from public, anon, authenticated;
grant execute on function public.review_site_submission(uuid, boolean, text, uuid[]) to service_role;
revoke all on function public.decide_site_submission(uuid, boolean, text, timestamptz, uuid[]) from public, anon, authenticated;
grant execute on function public.decide_site_submission(uuid, boolean, text, timestamptz, uuid[]) to authenticated;
revoke all on function public.site_submission_media(public.diver_sites) from public, anon, authenticated;
-- The storage policies run these as the caller.
revoke all on function public.site_media_site(text) from public, anon, authenticated;
revoke all on function public.site_media_is_public(text) from public, anon, authenticated;
revoke all on function public.site_media_can_add(text) from public, anon, authenticated;
revoke all on function public.site_media_in_review(text) from public, anon, authenticated;
grant execute on function public.site_media_is_public(text) to anon, authenticated;
grant execute on function public.site_media_can_add(text) to authenticated;
grant execute on function public.site_media_in_review(text) to authenticated;

-- Everyone's download of divers' sites, with their media.
create or replace view public.community_sites
with (security_invoker = true) as
select
  d.id,
  d.name,
  coalesce(d.region, '')       as area,
  coalesce(d.state_region, '') as state,
  d.country_code,
  extensions.st_y(d.location::extensions.geometry) as latitude,
  extensions.st_x(d.location::extensions.geometry) as longitude,
  d.pin_precision as pin,
  d.site_types    as types,
  d.sources,
  d.details,
  d.credit,
  d.updated_at,
  d.media
from public.dive_sites d
where d.status = 'approved' and d.credit is not null and d.country_code is not null;
