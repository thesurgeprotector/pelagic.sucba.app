-- Editing a submitted site during review (Serge, 2027-01-01), and no
-- submission without the required information.
--
-- A reviewer can change a submission's name, pin and place, kinds of dive
-- and details before publishing it. What they publish goes live at once. The
-- diver's own version is kept in `site_edits`, and the diver is told what
-- changed and accepts or rejects it. No answer within 14 days counts as
-- accepted. Rejecting changes nothing by itself: it comes back to the
-- reviewers with the diver's reason, and they keep the edits, go back to the
-- diver's version, or change the site again.
--
-- `fields` below is the part of a site a reviewer may change:
--   {"name", "location", "types", "details"}, as in the DiverSite payload.

-- ---------------------------------------------------------------------------
-- Required information
-- ---------------------------------------------------------------------------

-- The same rule as PelagicKit DiverSite.submissionProblems, apart from the
-- photo permission (without it the photos are left out).
create or replace function public.site_submission_complete(payload jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(trim(payload ->> 'name'), '') <> ''
    and public.payload_number(payload #>> '{location,coordinate,latitude}') between -90 and 90
    and public.payload_number(payload #>> '{location,coordinate,longitude}') between -180 and 180
    and coalesce(payload #>> '{location,countryCode}', '') ~* '^[a-z]{2}$'
    and trim(concat(payload #>> '{location,region}', payload #>> '{location,city}', payload #>> '{location,stateOrRegion}')) <> ''
    and case when jsonb_typeof(payload -> 'types') = 'array' then jsonb_array_length(payload -> 'types') > 0 else false end
    and case when jsonb_typeof(payload #> '{details,access}') = 'array' then jsonb_array_length(payload #> '{details,access}') > 0 else false end
    and char_length(trim(coalesce(payload #>> '{details,summary}', ''))) >= 10;
$$;

-- As before, but a submission that lacks something required doesn't wait for
-- review (`submission_status` stays null, so no queue and no alert) until the
-- diver completes it. One already waiting stays.
create or replace function public.diver_sites_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  lat double precision := public.payload_number(new.payload #>> '{location,coordinate,latitude}');
  lon double precision := public.payload_number(new.payload #>> '{location,coordinate,longitude}');
  waiting boolean := false;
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
  if tg_op = 'UPDATE' then
    waiting := old.submission_status is not distinct from 'pending' and old.submitted_at is not distinct from new.submitted_at;
  end if;
  new.submission_status := case when jsonb_typeof(new.payload -> 'submission') = 'object'
    then coalesce(new.payload #>> '{submission,review,status}',
                  case when waiting or public.site_submission_complete(new.payload) then 'pending' end) end;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Edits
-- ---------------------------------------------------------------------------

create table public.site_edits (
  id          uuid primary key default gen_random_uuid(),
  site_id     uuid not null references public.diver_sites (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  -- The site as the diver sent it, and as it was published (`fields`).
  original    jsonb not null,
  edited      jsonb not null,
  -- sent: waiting for the diver (accepted once 14 days pass).
  -- settled: rejected, and a reviewer decided what to do (`outcome`).
  status      text not null check (status in ('sent', 'accepted', 'rejected', 'settled')),
  -- The diver's reason for rejecting.
  note        text check (char_length(note) <= 2000),
  outcome     text check (outcome in ('kept', 'restored', 'changed')),
  created_at  timestamptz not null default now(),
  answered_at timestamptz,
  settled_at  timestamptz
);
create index site_edits_user_idx on public.site_edits (user_id, created_at);
create index site_edits_site_idx on public.site_edits (site_id);
create index site_edits_rejected_idx on public.site_edits (answered_at) where status = 'rejected';
alter table public.site_edits enable row level security;
-- No policies and no grants: only the functions below touch it.
revoke all on public.site_edits from anon, authenticated;

create or replace function public.site_fields(payload jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'name', payload -> 'name', 'location', payload -> 'location', 'types', payload -> 'types', 'details', payload -> 'details');
$$;

-- When an unanswered edit counts as accepted.
create or replace function public.site_edit_answer_by(created_at timestamptz)
returns timestamptz
language sql
immutable
set search_path = ''
as $$
  select created_at + interval '336 hours';
$$;

-- Puts a diver's site on the public list, or updates its page. `payload` is
-- what to publish (the diver's, or with a reviewer's edits); `media` null
-- keeps the page's photos and videos.
create or replace function public.publish_diver_site(s public.diver_sites, payload jsonb, media jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  site_name text := nullif(trim(payload ->> 'name'), '');
  country text := upper(payload #>> '{location,countryCode}');
  lat double precision := public.payload_number(payload #>> '{location,coordinate,latitude}');
  lon double precision := public.payload_number(payload #>> '{location,coordinate,longitude}');
  credit jsonb;
  details jsonb;
begin
  if site_name is null or not coalesce(lat between -90 and 90 and lon between -180 and 180, false)
     or coalesce(country, '') !~ '^[A-Z]{2}$' then
    raise exception 'Site % needs a name, a pin and a country to publish', s.id;
  end if;
  credit := case when nullif(trim(s.payload #>> '{submission,credit,name}'), '') is not null
    then jsonb_build_object('name', trim(s.payload #>> '{submission,credit,name}'))
    else jsonb_build_object('anonymous', true) end;
  details := case when jsonb_typeof(payload -> 'details') = 'object' then payload -> 'details' end;
  insert into public.dive_sites as d (
    id, name, location, country_code, region, state_region, max_depth_m, description,
    status, submitted_by, pin_precision, site_types, details, sources, verified_on, credit, media)
  values (
    s.id, site_name, extensions.st_setsrid(extensions.st_makepoint(lon, lat), 4326)::extensions.geography, country,
    nullif(payload #>> '{location,region}', ''),
    nullif(payload #>> '{location,stateOrRegion}', ''),
    public.payload_number(details ->> 'depthMaxMeters'),
    nullif(details ->> 'summary', ''),
    'approved',
    -- An anonymous credit leaves no account on the public row.
    case when credit ? 'name' then s.user_id end,
    'site',
    coalesce(array(select jsonb_array_elements_text(case when jsonb_typeof(payload -> 'types') = 'array' then payload -> 'types' else '[]'::jsonb end)), '{}'),
    details,
    jsonb_build_array('pelagic:diver/' || to_char(now() at time zone 'utc', 'YYYY-MM-DD')),
    (now() at time zone 'utc')::date,
    credit,
    coalesce(publish_diver_site.media, '[]'::jsonb))
  on conflict (id) do update set
    name = excluded.name, location = excluded.location, country_code = excluded.country_code,
    region = excluded.region, state_region = excluded.state_region, max_depth_m = excluded.max_depth_m,
    description = excluded.description, status = 'approved', submitted_by = excluded.submitted_by,
    site_types = excluded.site_types, details = excluded.details, verified_on = excluded.verified_on,
    credit = excluded.credit, media = coalesce(publish_diver_site.media, d.media), updated_at = now();
end;
$$;

-- As before, with the reviewer's edits (`edits`: fields, or null for none).
drop function public.review_site_submission(uuid, boolean, text, uuid[]);
create function public.review_site_submission(submission_id uuid, approve boolean, note text default null, excluded_media uuid[] default '{}', edits jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.diver_sites;
  review jsonb;
  media jsonb;
  original jsonb;
  edited jsonb;
  own boolean;
begin
  select * into s from public.diver_sites where id = submission_id and not deleted for update;
  if not found then
    raise exception 'No site %', submission_id;
  end if;
  if s.submission_status is null then
    raise exception 'Site % was not submitted (or was withdrawn)', submission_id;
  end if;

  if approve then
    -- Only files the diver may share, that arrived before the version under
    -- review, and that the reviewer didn't leave out.
    select coalesce(jsonb_agg(m.value order by m.ordinality), '[]'::jsonb) into media
      from jsonb_array_elements(public.site_submission_media(s)) with ordinality as m(value, ordinality)
     where not ((m.value ->> 'id')::uuid = any (coalesce(excluded_media, '{}')));
    original := public.site_fields(s.payload);
    edited := case when jsonb_typeof(edits) = 'object' then public.site_fields(s.payload || edits) else original end;
    perform public.publish_diver_site(s, s.payload || edited, media);
    -- A newer review replaces any edit still open.
    update public.site_edits x set status = 'settled', outcome = 'changed', settled_at = now()
     where x.site_id = s.id and x.status in ('sent', 'rejected');
    if edited <> original then
      -- A reviewer's own site: nobody to ask.
      own := s.user_id is not distinct from (select auth.uid());
      insert into public.site_edits (site_id, user_id, original, edited, status, answered_at)
      values (s.id, s.user_id, original, edited, case when own then 'accepted' else 'sent' end, case when own then now() end);
      if own then s.payload := s.payload || edited; end if;
    end if;
  end if;

  review := jsonb_build_object(
    'status', case when approve then 'approved' else 'rejected' end,
    'note', note,
    'reviewedAt', to_char(clock_timestamp() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'publishedSiteID', case when approve then upper(s.id::text) end);
  update public.diver_sites
     set payload = jsonb_set(s.payload, '{submission,review}', jsonb_strip_nulls(review)),
         modified_at = greatest(clock_timestamp(), modified_at + interval '1 millisecond')
   where id = s.id;
end;
$$;

drop function public.decide_site_submission(uuid, boolean, text, timestamptz, uuid[]);
create function public.decide_site_submission(submission_id uuid, approve boolean, note text, seen_version timestamptz, excluded_media uuid[] default '{}', edits jsonb default null)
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
  perform public.review_site_submission(submission_id, approve, nullif(trim(note), ''), excluded_media, edits);
end;
$$;

-- The signed-in diver's edited sites, newest first.
create function public.my_site_edits()
returns table (id uuid, site_id uuid, original jsonb, edited jsonb, status text, note text, outcome text, created_at timestamptz, answer_by timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select e.id, e.site_id, e.original, e.edited,
    case when e.status = 'sent' and public.site_edit_answer_by(e.created_at) <= now() then 'accepted' else e.status end,
    e.note, e.outcome, e.created_at, public.site_edit_answer_by(e.created_at)
  from public.site_edits e
  where e.user_id = (select auth.uid())
  order by e.created_at desc, e.id
  limit 100;
$$;

-- The diver's answer. Accepting also puts the edits on their own copy, if
-- they haven't changed it since. PT409: already answered, or too late.
create function public.answer_site_edit(edit_id uuid, accept boolean, note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  e public.site_edits;
begin
  update public.site_edits x
     set status = case when accept then 'accepted' else 'rejected' end,
         note = case when not accept then left(nullif(trim(answer_site_edit.note), ''), 2000) end,
         answered_at = now()
   where x.id = edit_id and x.user_id = (select auth.uid()) and x.status = 'sent'
     and public.site_edit_answer_by(x.created_at) > now()
  returning * into e;
  if not found then
    raise exception 'This edit was already answered' using errcode = 'PT409';
  end if;
  if accept then
    update public.diver_sites s
       set payload = s.payload || e.edited,
           modified_at = greatest(clock_timestamp(), s.modified_at + interval '1 millisecond')
     where s.id = e.site_id and not s.deleted and public.site_fields(s.payload) = e.original;
  end if;
end;
$$;

-- For reviewers: edits a diver rejected, oldest first. No account is shown.
create function public.rejected_site_edits()
returns table (id uuid, site_id uuid, original jsonb, edited jsonb, status text, note text, outcome text, created_at timestamptz, answer_by timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.require_reviewer();
  return query
    select e.id, e.site_id, e.original, e.edited, e.status, e.note, e.outcome, e.created_at, public.site_edit_answer_by(e.created_at)
    from public.site_edits e
    where e.status = 'rejected'
    order by e.answered_at, e.id
    limit 200;
end;
$$;

-- A reviewer's decision on a rejected edit: 'kept' leaves the page alone,
-- 'restored' publishes the diver's version, 'changed' publishes `fields`.
create function public.settle_site_edit(edit_id uuid, outcome text, fields jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  e public.site_edits;
  s public.diver_sites;
begin
  perform public.require_reviewer();
  if outcome is null or outcome not in ('kept', 'restored', 'changed') or (outcome = 'changed' and jsonb_typeof(fields) is distinct from 'object') then
    raise exception 'Unknown decision' using errcode = '22023';
  end if;
  update public.site_edits x set status = 'settled', outcome = settle_site_edit.outcome, settled_at = now()
   where x.id = edit_id and x.status = 'rejected'
  returning * into e;
  if not found then
    raise exception 'This edit was already settled' using errcode = 'PT409';
  end if;
  if settle_site_edit.outcome = 'kept' then return; end if;
  if settle_site_edit.outcome = 'changed' then
    -- So the diver sees what is public now.
    e.edited := public.site_fields(e.edited || fields);
    update public.site_edits x set edited = e.edited where x.id = e.id;
  end if;
  select * into s from public.diver_sites where id = e.site_id;
  perform public.publish_diver_site(s, s.payload || case when settle_site_edit.outcome = 'restored' then e.original else e.edited end, null);
end;
$$;

-- ---------------------------------------------------------------------------
-- Phone notifications: divers about edits, reviewers about rejections
-- ---------------------------------------------------------------------------

-- Any signed-in diver's phone can be registered now. Submission alerts still
-- go only to reviewers (the join below).
alter table public.review_devices drop constraint review_devices_user_id_fkey;
alter table public.review_devices add constraint review_devices_user_id_fkey
  foreign key (user_id) references auth.users (id) on delete cascade;

create or replace function public.register_review_device(device_token text, apns_environment text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  insert into public.review_devices as d (token, user_id, environment)
  values (device_token, (select auth.uid()), apns_environment)
  on conflict (token) do update set
    user_id = excluded.user_id, environment = excluded.environment, updated_at = now();
end;
$$;

-- The number on the app's icon: edits this account should answer, and for a
-- reviewer the sites and rejected edits waiting.
create function public.alert_count(account uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select (select count(*) from public.site_edits e
          where e.user_id = account and e.status = 'sent' and public.site_edit_answer_by(e.created_at) > now())
    + case when exists (select 1 from public.reviewers r where r.user_id = account) then
        (select count(*) from public.diver_sites w where w.submission_status = 'pending' and not w.deleted)
        + (select count(*) from public.site_edits e where e.status = 'rejected')
      else 0 end;
$$;

create or replace function public.submission_alert_targets(site uuid, secret text)
returns table (site_name text, token text, environment text, waiting bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from vault.decrypted_secrets v
                 where v.name = 'submission_alert_secret' and v.decrypted_secret = submission_alert_targets.secret) then
    raise exception 'Wrong alert secret' using errcode = '42501';
  end if;
  return query
    select s.name, d.token, d.environment, public.alert_count(d.user_id)
    from public.diver_sites s
    cross join public.review_devices d
    join public.reviewers r on r.user_id = d.user_id
    where s.id = site and s.submission_status = 'pending' and not s.deleted;
end;
$$;

-- For the Edge Function only: whom to tell about an edit. `event` is
-- 'edited' (to the diver) or 'rejected' (to the reviewers).
create function public.site_edit_alert_targets(edit uuid, secret text)
returns table (event text, site_name text, token text, environment text, waiting bigint)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from vault.decrypted_secrets v
                 where v.name = 'submission_alert_secret' and v.decrypted_secret = site_edit_alert_targets.secret) then
    raise exception 'Wrong alert secret' using errcode = '42501';
  end if;
  return query
    select case e.status when 'sent' then 'edited' else 'rejected' end, e.edited ->> 'name', d.token, d.environment, public.alert_count(d.user_id)
    from public.site_edits e
    cross join public.review_devices d
    where e.id = edit
      and ((e.status = 'sent' and d.user_id = e.user_id)
        or (e.status = 'rejected' and exists (select 1 from public.reviewers r where r.user_id = d.user_id)));
end;
$$;

create function public.site_edits_alert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target text;
  secret text;
begin
  if not ((tg_op = 'INSERT' and new.status = 'sent') or (tg_op = 'UPDATE' and new.status = 'rejected' and old.status <> 'rejected')) then
    return null;
  end if;
  select decrypted_secret into target from vault.decrypted_secrets where name = 'submission_alert_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'submission_alert_secret';
  if target is null or secret is null then return null; end if;
  perform net.http_post(
    url := target,
    body := jsonb_build_object('edit', new.id),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-alert-secret', secret));
  return null;
exception when others then
  raise warning 'edit alert not sent: %', sqlerrm;
  return null;
end;
$$;
create trigger a_alert after insert or update on public.site_edits
  for each row execute function public.site_edits_alert();

-- Supabase grants new functions to anon and authenticated by default.
revoke all on function public.review_site_submission(uuid, boolean, text, uuid[], jsonb) from public, anon, authenticated;
grant execute on function public.review_site_submission(uuid, boolean, text, uuid[], jsonb) to service_role;
revoke all on function public.decide_site_submission(uuid, boolean, text, timestamptz, uuid[], jsonb) from public, anon, authenticated;
grant execute on function public.decide_site_submission(uuid, boolean, text, timestamptz, uuid[], jsonb) to authenticated;
revoke all on function public.publish_diver_site(public.diver_sites, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.my_site_edits() from public, anon, authenticated;
grant execute on function public.my_site_edits() to authenticated;
revoke all on function public.answer_site_edit(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.answer_site_edit(uuid, boolean, text) to authenticated;
revoke all on function public.rejected_site_edits() from public, anon, authenticated;
grant execute on function public.rejected_site_edits() to authenticated;
revoke all on function public.settle_site_edit(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.settle_site_edit(uuid, text, jsonb) to authenticated;
revoke all on function public.alert_count(uuid) from public, anon, authenticated;
revoke all on function public.site_edit_alert_targets(uuid, text) from public, anon, authenticated;
grant execute on function public.site_edit_alert_targets(uuid, text) to service_role;
revoke all on function public.site_edits_alert() from public, anon, authenticated;
