-- Pelagic: initial schema.
--
-- Every synced table has the same core shape, so every client (iOS now,
-- Android and the web later) syncs them the same way:
--
--   id           uuid, made by the client
--   user_id      owner, always auth.uid() (set by default, never changeable)
--   modified_at  when the client last changed the row (client clock, UTC).
--                Last write wins: an update with an older modified_at is
--                ignored, so a stale device can never overwrite newer data.
--   deleted      tombstone. Rows are never hard-deleted by sync, so other
--                devices learn about deletes.
--   payload      the whole object as JSON (the PelagicKit Codable shape,
--                dates as ISO 8601 UTC strings, every value metric).
--   updated_at   server clock, set on every accepted write. Clients pull
--                rows with updated_at after their last cursor.
--
-- A few payload fields are copied into columns by triggers, for queries
-- (map, stats, friends' feeds later). Clients never write those columns.

create extension if not exists postgis with schema extensions;

-- ---------------------------------------------------------------------------
-- Shared trigger: last write wins, owner and server clock are protected.
-- ---------------------------------------------------------------------------

create or replace function public.sync_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    -- A write from a device with older data is dropped silently: the
    -- device pulls the newer row on its next sync.
    if new.modified_at < old.modified_at then
      return old;
    end if;
    new.user_id := old.user_id;
  end if;
  new.updated_at := clock_timestamp();
  if new.deleted then
    new.payload := '{}'::jsonb;
  end if;
  return new;
end;
$$;

-- Parses an ISO 8601 string from a payload; null when missing or invalid.
create or replace function public.payload_timestamp(value text)
returns timestamptz
language plpgsql
stable
set search_path = ''
as $$
begin
  return value::timestamptz;
exception when others then
  return null;
end;
$$;

create or replace function public.payload_number(value text)
returns double precision
language plpgsql
immutable
set search_path = ''
as $$
begin
  return value::double precision;
exception when others then
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Profiles: one row per diver (id = auth user id). Name, photo flag and
-- certifications are in the payload; the photo is in the avatars bucket.
-- ---------------------------------------------------------------------------

create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  modified_at timestamptz not null,
  deleted     boolean not null default false,
  payload     jsonb not null default '{}'::jsonb,
  updated_at  timestamptz not null default clock_timestamp(),
  display_name text,
  constraint profiles_own_row check (id = user_id)
);

create or replace function public.profiles_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.display_name := nullif(new.payload ->> 'name', '');
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Logbook settings: one row per diver (id = auth user id).
-- ---------------------------------------------------------------------------

create table public.logbook_settings (
  id          uuid primary key references auth.users (id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  modified_at timestamptz not null,
  deleted     boolean not null default false,
  payload     jsonb not null default '{}'::jsonb,
  updated_at  timestamptz not null default clock_timestamp(),
  constraint logbook_settings_own_row check (id = user_id)
);

-- ---------------------------------------------------------------------------
-- Dive site registry (pillar 4). Users submit sites; they are public once
-- approved. Not synced by the app yet; here so dives can point at sites.
-- ---------------------------------------------------------------------------

create type public.site_status as enum ('pending', 'approved', 'rejected');

create table public.dive_sites (
  id            uuid primary key default gen_random_uuid(),
  name          text not null check (length(trim(name)) > 0),
  location      extensions.geography (point, 4326) not null,
  country_code  text check (country_code ~ '^[A-Z]{2}$'),
  region        text,
  max_depth_m   double precision check (max_depth_m > 0),
  description   text,
  status        public.site_status not null default 'pending',
  submitted_by  uuid default auth.uid() references auth.users (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create index dive_sites_location_idx on public.dive_sites using gist (location);
create index dive_sites_status_idx on public.dive_sites (status);

-- ---------------------------------------------------------------------------
-- Dives.
-- ---------------------------------------------------------------------------

create table public.dives (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  modified_at   timestamptz not null,
  deleted       boolean not null default false,
  payload       jsonb not null default '{}'::jsonb,
  updated_at    timestamptz not null default clock_timestamp(),
  -- Copied from payload by dives_columns(). Metric.
  start_time    timestamptz,
  manual_number integer,
  site_name     text,
  site_id       uuid references public.dive_sites (id) on delete set null,
  country_code  text,
  location      extensions.geography (point, 4326),
  max_depth_m   double precision,
  duration_s    double precision
);

create index dives_user_updated_idx on public.dives (user_id, updated_at);
create index dives_user_start_idx on public.dives (user_id, start_time desc) where not deleted;
create index dives_location_idx on public.dives using gist (location);

create or replace function public.dives_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  lat double precision := public.payload_number(new.payload #>> '{location,coordinate,latitude}');
  lon double precision := public.payload_number(new.payload #>> '{location,coordinate,longitude}');
  site uuid;
begin
  new.start_time    := public.payload_timestamp(new.payload ->> 'startTime');
  new.manual_number := (public.payload_number(new.payload ->> 'manualNumber'))::integer;
  new.site_name     := nullif(new.payload #>> '{location,siteName}', '');
  new.country_code  := nullif(upper(new.payload #>> '{location,countryCode}'), '');
  new.max_depth_m   := public.payload_number(new.payload #>> '{details,maxDepthMeters}');
  new.duration_s    := public.payload_number(new.payload #>> '{details,durationSeconds}');
  new.location := case
    when lat between -90 and 90 and lon between -180 and 180
      then extensions.st_setsrid(extensions.st_makepoint(lon, lat), 4326)::extensions.geography
    else null
  end;
  begin
    site := (new.payload #>> '{location,siteID}')::uuid;
  exception when others then
    site := null;
  end;
  -- Only link sites that exist, so a dive never fails to save.
  new.site_id := (select s.id from public.dive_sites s where s.id = site);
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Gear locker items.
-- ---------------------------------------------------------------------------

create table public.gear_items (
  id          uuid primary key,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  modified_at timestamptz not null,
  deleted     boolean not null default false,
  payload     jsonb not null default '{}'::jsonb,
  updated_at  timestamptz not null default clock_timestamp(),
  kind        text,
  name        text
);

create index gear_items_user_updated_idx on public.gear_items (user_id, updated_at);

create or replace function public.gear_items_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.kind := new.payload ->> 'kind';
  new.name := new.payload ->> 'name';
  return new;
end;
$$;

create index profiles_user_updated_idx on public.profiles (user_id, updated_at);
create index logbook_settings_user_updated_idx on public.logbook_settings (user_id, updated_at);

-- Triggers fire in name order: a_guard first, then b_columns.
create trigger a_guard before insert or update on public.profiles for each row execute function public.sync_guard();
create trigger b_columns before insert or update on public.profiles for each row execute function public.profiles_columns();
create trigger a_guard before insert or update on public.logbook_settings for each row execute function public.sync_guard();
create trigger a_guard before insert or update on public.dives for each row execute function public.sync_guard();
create trigger b_columns before insert or update on public.dives for each row execute function public.dives_columns();
create trigger a_guard before insert or update on public.gear_items for each row execute function public.sync_guard();
create trigger b_columns before insert or update on public.gear_items for each row execute function public.gear_items_columns();

-- ---------------------------------------------------------------------------
-- Row Level Security. The app only ever has the anon key; these policies
-- are the whole of the security model.
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.logbook_settings enable row level security;
alter table public.dives enable row level security;
alter table public.gear_items enable row level security;
alter table public.dive_sites enable row level security;

-- Own rows only. No delete policy: sync deletes with tombstones.
create policy "own profile: read"   on public.profiles for select to authenticated using (user_id = (select auth.uid()));
create policy "own profile: insert" on public.profiles for insert to authenticated with check (user_id = (select auth.uid()) and id = (select auth.uid()));
create policy "own profile: update" on public.profiles for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "own settings: read"   on public.logbook_settings for select to authenticated using (user_id = (select auth.uid()));
create policy "own settings: insert" on public.logbook_settings for insert to authenticated with check (user_id = (select auth.uid()) and id = (select auth.uid()));
create policy "own settings: update" on public.logbook_settings for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "own dives: read"   on public.dives for select to authenticated using (user_id = (select auth.uid()));
create policy "own dives: insert" on public.dives for insert to authenticated with check (user_id = (select auth.uid()));
create policy "own dives: update" on public.dives for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy "own gear: read"   on public.gear_items for select to authenticated using (user_id = (select auth.uid()));
create policy "own gear: insert" on public.gear_items for insert to authenticated with check (user_id = (select auth.uid()));
create policy "own gear: update" on public.gear_items for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Sites: everyone signed in sees approved sites and their own submissions.
-- Users can submit (always pending); review happens with the service role.
create policy "sites: read approved or own" on public.dive_sites for select to authenticated
  using (status = 'approved' or submitted_by = (select auth.uid()));
create policy "sites: submit" on public.dive_sites for insert to authenticated
  with check (submitted_by = (select auth.uid()) and status = 'pending');

-- ---------------------------------------------------------------------------
-- Storage: private buckets, one folder per user (first path segment is the
-- user id).
--   dive-photos/<user id>/<photo id>             original image
--   dive-photos/<user id>/<photo id>-thumb.jpg   640 px thumbnail
--   avatars/<user id>/avatar.jpg                 profile photo
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('dive-photos', 'dive-photos', false), ('avatars', 'avatars', false)
on conflict (id) do nothing;

create policy "own files: read" on storage.objects for select to authenticated
  using (bucket_id in ('dive-photos', 'avatars') and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "own files: upload" on storage.objects for insert to authenticated
  with check (bucket_id in ('dive-photos', 'avatars') and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "own files: replace" on storage.objects for update to authenticated
  using (bucket_id in ('dive-photos', 'avatars') and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "own files: delete" on storage.objects for delete to authenticated
  using (bucket_id in ('dive-photos', 'avatars') and (storage.foldername(name))[1] = (select auth.uid())::text);
