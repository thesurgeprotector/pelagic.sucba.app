-- Reviewing submissions from the app, and the public list the app downloads
-- (Serge, 2026-12-24).
--
-- Until now the team reviewed in the SQL editor. Accounts listed in
-- `reviewers` can now do it from Profile > Review Submissions, through the
-- functions below. Every function checks the account itself, so nothing here
-- widens what other divers can read. The SQL editor route still works.
--
-- Make an account a reviewer (SQL editor, as the project owner):
--   insert into public.reviewers (user_id)
--     select id from auth.users where email = '<their account email>';
-- Take it away:
--   delete from public.reviewers where user_id = '<id>';
--
-- Errors the app handles: 42501 = not a reviewer; PT409 (HTTP 409) = the
-- submission was changed, withdrawn or already reviewed since it was loaded.

create table public.reviewers (
  user_id  uuid primary key references auth.users (id) on delete cascade,
  added_at timestamptz not null default now()
);
alter table public.reviewers enable row level security;
-- No policies and no grants: the app can't list, add or remove reviewers.
revoke all on public.reviewers from anon, authenticated;

-- Whether the signed-in account may review. The app asks this to decide
-- whether to show the review screen.
create or replace function public.is_reviewer()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.reviewers r where r.user_id = (select auth.uid()));
$$;

create or replace function public.require_reviewer()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_reviewer() then
    raise exception 'Only reviewers can do this' using errcode = '42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Dive sites
-- ---------------------------------------------------------------------------

-- Pending submissions, oldest first. `payload` is the DiverSite as the diver
-- sent it; `version` goes back with the decision, so a reviewer can't
-- publish edits they haven't seen. `nearby` lists public sites within 2 km:
-- [{"id", "name", "meters"}], nearest first. The diver's account is left out.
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
    select s.id, s.payload, s.submitted_at, s.updated_at,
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

-- Publishes or declines, as review_site_submission does.
create or replace function public.decide_site_submission(submission_id uuid, approve boolean, note text, seen_version timestamptz)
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
  perform public.review_site_submission(submission_id, approve, nullif(trim(note), ''));
end;
$$;

-- ---------------------------------------------------------------------------
-- Species sightings entered by hand
-- ---------------------------------------------------------------------------

-- The team's decisions. A sighting stays in its dive's payload; a decision
-- counts for the name it was made on, so a renamed sighting is queued again.
create table public.species_reviews (
  dive_id     uuid not null references public.dives (id) on delete cascade,
  sighting_id uuid not null,
  name        text not null,
  accepted    boolean not null,
  note        text,
  reviewed_by uuid references auth.users (id) on delete set null,
  reviewed_at timestamptz not null default now(),
  primary key (dive_id, sighting_id)
);
alter table public.species_reviews enable row level security;
revoke all on public.species_reviews from anon, authenticated;

-- Same columns as before. Reviewed sightings leave the queue, and a payload
-- with odd values is skipped instead of failing the whole queue.
create or replace view public.species_submission_queue
with (security_invoker = true) as
select
  q.dive_id, q.sighting_id, q.name, q.count, q.note,
  q.start_time, q.site_name, q.country_code, q.latitude, q.longitude, q.user_id, q.updated_at
from (
  select
    d.id as dive_id,
    case when s.value ->> 'id' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (s.value ->> 'id')::uuid end as sighting_id,
    s.value ->> 'name' as name,
    case when public.payload_number(s.value ->> 'count') between 0 and 1000000
      then public.payload_number(s.value ->> 'count')::integer end as count,
    nullif(s.value ->> 'note', '') as note,
    d.start_time,
    d.site_name,
    d.country_code,
    extensions.st_y(d.location::extensions.geometry) as latitude,
    extensions.st_x(d.location::extensions.geometry) as longitude,
    d.user_id,
    d.updated_at
  from public.dives d
  cross join lateral jsonb_array_elements(
    case when jsonb_typeof(d.payload -> 'species') = 'array' then d.payload -> 'species' else '[]'::jsonb end) as s(value)
  where not d.deleted
    and s.value -> 'submitForReview' = 'true'::jsonb
    and s.value ->> 'speciesID' is null
) q
where q.sighting_id is not null
  and nullif(trim(q.name), '') is not null
  and not exists (
    select 1 from public.species_reviews r
    where r.dive_id = q.dive_id and r.sighting_id = q.sighting_id and r.name = q.name)
order by q.updated_at;

create or replace function public.pending_species_sightings()
returns table (dive_id uuid, sighting_id uuid, name text, count integer, note text, start_time timestamptz,
               site_name text, country_code text, latitude double precision, longitude double precision)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.require_reviewer();
  return query
    select q.dive_id, q.sighting_id, q.name, q.count, q.note, q.start_time, q.site_name, q.country_code, q.latitude, q.longitude
    from public.species_submission_queue q
    limit 200;
end;
$$;

-- Records a decision on the name the reviewer saw. Listing accepted names as
-- public sightings comes later (docs/species.md).
create or replace function public.decide_species_sighting(for_dive uuid, for_sighting uuid, seen_name text, accept boolean, reviewer_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.require_reviewer();
  if not exists (select 1 from public.species_submission_queue q
                 where q.dive_id = for_dive and q.sighting_id = for_sighting and q.name = seen_name) then
    raise exception 'This sighting changed or was already reviewed' using errcode = 'PT409';
  end if;
  insert into public.species_reviews as r (dive_id, sighting_id, name, accepted, note, reviewed_by)
  values (for_dive, for_sighting, seen_name, accept, nullif(trim(reviewer_note), ''), (select auth.uid()))
  on conflict (dive_id, sighting_id) do update set
    name = excluded.name, accepted = excluded.accepted, note = excluded.note,
    reviewed_by = excluded.reviewed_by, reviewed_at = now();
end;
$$;

-- Supabase grants new functions to anon and authenticated by default.
revoke all on function public.is_reviewer() from public, anon, authenticated;
revoke all on function public.require_reviewer() from public, anon, authenticated;
revoke all on function public.pending_site_submissions() from public, anon, authenticated;
revoke all on function public.decide_site_submission(uuid, boolean, text, timestamptz) from public, anon, authenticated;
revoke all on function public.pending_species_sightings() from public, anon, authenticated;
revoke all on function public.decide_species_sighting(uuid, uuid, text, boolean, text) from public, anon, authenticated;
grant execute on function public.is_reviewer() to authenticated;
grant execute on function public.pending_site_submissions() to authenticated;
grant execute on function public.decide_site_submission(uuid, boolean, text, timestamptz) to authenticated;
grant execute on function public.pending_species_sightings() to authenticated;
grant execute on function public.decide_species_sighting(uuid, uuid, text, boolean, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Published divers' sites, as every app downloads them (signed in or not).
-- The curated sites (credit is null) ship inside the app instead.
-- ---------------------------------------------------------------------------

create view public.community_sites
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
  d.updated_at
from public.dive_sites d
where d.status = 'approved' and d.credit is not null and d.country_code is not null;

revoke all on public.community_sites from anon, authenticated;
grant select on public.community_sites to anon, authenticated;
