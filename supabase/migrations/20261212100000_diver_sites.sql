-- Divers' own dive sites, and submitting them to the public site list
-- (Serge, 2026-12-12).
--
-- A diver adds a site in Profile > My Dive Sites. It is private and syncs
-- like gear (`diver_sites`, the shared synced shape). Switching on "Submit
-- to public dive sites" puts a `submission` in the payload: the credit
-- (their profile name, or "a <app> user") and when they sent it. The team
-- reviews it here and publishes it into `dive_sites`; the decision goes back
-- into the payload as `submission.review`, which devices pull like any edit.
--
-- Payload (PelagicKit `DiverSite`, metric):
--   { id, name, location: { siteName, coordinate: {latitude, longitude},
--     country, countryCode, stateOrRegion, region, ... }, types: [...],
--     details: { SiteDetails }, createdAt,
--     submission: { credit: {"name": "..."} | {"anonymous": true},
--                   submittedAt, review: { status, note, reviewedAt,
--                   publishedSiteID } | null } | null }
--
-- To review (SQL editor, as the project owner):
--   select * from public.site_submission_queue;
--   select public.review_site_submission('<id>', true);                -- publish
--   select public.review_site_submission('<id>', false, 'Why not');    -- decline
-- See docs/dive-sites.md.

create table public.diver_sites (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  modified_at   timestamptz not null,
  deleted       boolean not null default false,
  payload       jsonb not null default '{}'::jsonb,
  updated_at    timestamptz not null default clock_timestamp(),
  -- Copied from payload by diver_sites_columns().
  name          text,
  country_code  text,
  location      extensions.geography (point, 4326),
  -- 'pending', 'approved' or 'rejected' when submitted; null when private.
  submission_status text check (submission_status in ('pending', 'approved', 'rejected')),
  submitted_at  timestamptz
);

create index diver_sites_user_updated_idx on public.diver_sites (user_id, updated_at);
create index diver_sites_pending_idx on public.diver_sites (submitted_at) where submission_status = 'pending' and not deleted;

-- Only the team decides a review. A diver's device can send, edit, withdraw
-- or (after a "no") resubmit, but whatever review it sends is replaced by
-- the server's, and a published site cannot be withdrawn from the app.
-- The team's writes (review_site_submission, the SQL editor, the service
-- role) don't run as `authenticated` and pass through.
create or replace function public.diver_sites_review_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  old_submission jsonb := case when tg_op = 'UPDATE' then old.payload -> 'submission' else null end;
  new_submission jsonb := new.payload -> 'submission';
begin
  if current_user not in ('authenticated', 'anon') or new.deleted then
    return new;
  end if;
  if jsonb_typeof(new_submission) is distinct from 'object' then
    -- Withdrawn (or never sent). A published site stays submitted.
    if old_submission #>> '{review,status}' = 'approved' then
      new.payload := jsonb_set(new.payload, '{submission}', old_submission);
    end if;
    return new;
  end if;
  if old_submission #>> '{review,status}' = 'approved' then
    -- Published: the credit and review stay as the team left them.
    new.payload := jsonb_set(new.payload, '{submission}', old_submission);
  elsif jsonb_typeof(old_submission) = 'object'
        and old_submission ->> 'submittedAt' is not distinct from new_submission ->> 'submittedAt' then
    -- Same submission: keep the server's review.
    new.payload := jsonb_set(new.payload, '{submission,review}', coalesce(old_submission -> 'review', 'null'::jsonb));
  else
    -- New or resubmitted: waiting for review.
    new.payload := jsonb_set(new.payload, '{submission,review}', 'null'::jsonb);
  end if;
  return new;
end;
$$;

create or replace function public.diver_sites_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  lat double precision := public.payload_number(new.payload #>> '{location,coordinate,latitude}');
  lon double precision := public.payload_number(new.payload #>> '{location,coordinate,longitude}');
begin
  new.name         := nullif(trim(new.payload ->> 'name'), '');
  new.country_code := nullif(upper(new.payload #>> '{location,countryCode}'), '');
  new.location := case
    when lat between -90 and 90 and lon between -180 and 180
      then extensions.st_setsrid(extensions.st_makepoint(lon, lat), 4326)::extensions.geography
    else null
  end;
  new.submitted_at := case when jsonb_typeof(new.payload -> 'submission') = 'object'
    then public.payload_timestamp(new.payload #>> '{submission,submittedAt}') end;
  new.submission_status := case when jsonb_typeof(new.payload -> 'submission') = 'object'
    then coalesce(new.payload #>> '{submission,review,status}', 'pending') end;
  return new;
end;
$$;

-- Triggers fire in name order: last write wins, then the review guard,
-- then the query columns.
create trigger a_guard before insert or update on public.diver_sites for each row execute function public.sync_guard();
create trigger b_review before insert or update on public.diver_sites for each row execute function public.diver_sites_review_guard();
create trigger c_columns before insert or update on public.diver_sites for each row execute function public.diver_sites_columns();

alter table public.diver_sites enable row level security;
create policy "own sites: read"   on public.diver_sites for select to authenticated using (user_id = (select auth.uid()));
create policy "own sites: insert" on public.diver_sites for insert to authenticated with check (user_id = (select auth.uid()));
create policy "own sites: update" on public.diver_sites for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, update on public.diver_sites to authenticated;

-- ---------------------------------------------------------------------------
-- Public sites from submissions: the credit line, and which submission
-- they came from (same id as the diver's site, so their dives link).
-- ---------------------------------------------------------------------------

alter table public.dive_sites
  -- {"name": "Serge"} or {"anonymous": true} (PelagicKit SiteCredit). Null
  -- for the curated lists' sites, which show no credit line.
  add column credit jsonb check (credit is null or jsonb_typeof(credit) = 'object');

-- The team's queue: pending submissions, oldest first, with what the page
-- will show. Not granted to the app's roles; only the project owner and
-- service role see it.
create view public.site_submission_queue
with (security_invoker = true) as
select
  s.id,
  s.name,
  s.country_code,
  s.payload #>> '{location,stateOrRegion}' as state_region,
  s.payload #>> '{location,region}' as area,
  extensions.st_y(s.location::extensions.geometry) as latitude,
  extensions.st_x(s.location::extensions.geometry) as longitude,
  s.payload -> 'types' as site_types,
  s.payload -> 'details' as details,
  case when s.payload #>> '{submission,credit,name}' is not null
    then 'Submitted by ' || (s.payload #>> '{submission,credit,name}')
    else 'Submitted by a diver (anonymous)' end as credit_line,
  s.submitted_at,
  s.user_id,
  exists (select 1 from public.dive_sites d where d.id = s.id) as republishing,
  (select string_agg(d.name || ' (' || round(extensions.st_distance(d.location, s.location))::text || ' m)', '; ')
     from public.dive_sites d
    where d.id <> s.id and d.status = 'approved' and extensions.st_dwithin(d.location, s.location, 2000)) as listed_within_2_km
from public.diver_sites s
where s.submission_status = 'pending' and not s.deleted
order by s.submitted_at;

revoke all on public.site_submission_queue from anon, authenticated;

-- Publishes (approve = true) or declines a submission, and writes the
-- decision back to the diver's site so their devices show it. Publishing
-- again after a resubmission updates the public row. Only the team can run
-- it: not exposed to the app's roles.
create or replace function public.review_site_submission(submission_id uuid, approve boolean, note text default null)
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
    insert into public.dive_sites as d (
      id, name, location, country_code, region, state_region, max_depth_m, description,
      status, submitted_by, pin_precision, site_types, details, sources, verified_on, credit)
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
      credit)
    on conflict (id) do update set
      name = excluded.name, location = excluded.location, country_code = excluded.country_code,
      region = excluded.region, state_region = excluded.state_region, max_depth_m = excluded.max_depth_m,
      description = excluded.description, status = 'approved', submitted_by = excluded.submitted_by,
      site_types = excluded.site_types, details = excluded.details, verified_on = excluded.verified_on,
      credit = excluded.credit, updated_at = now();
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

revoke all on function public.review_site_submission(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.review_site_submission(uuid, boolean, text) to service_role;
