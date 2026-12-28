-- Dives planned ahead (docs/divability-and-planning.md).
--
-- Private to the diver, in the shared synced shape: last write wins on
-- modified_at, deletes are tombstones. Plan sharing comes with trips.
--
-- Payload (PelagicKit `DivePlan`, metric, UTC):
--   { id, location: { DiveLocation }, water, startTime,
--     timeZoneIdentifier, maxDepthMeters, averageDepthMeters,
--     durationSeconds, tank: { TankUse }, rmvLitersPerMinute,
--     gear: { DiveGear }, extraItems: [...], packed: [...],
--     buddies: [...], notes, createdAt, loggedDiveID }

create table public.dive_plans (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  modified_at   timestamptz not null,
  deleted       boolean not null default false,
  payload       jsonb not null default '{}'::jsonb,
  updated_at    timestamptz not null default clock_timestamp()
);

create index dive_plans_user_updated_idx on public.dive_plans (user_id, updated_at);

create trigger a_guard before insert or update on public.dive_plans for each row execute function public.sync_guard();

alter table public.dive_plans enable row level security;
create policy "own plans: read"   on public.dive_plans for select to authenticated using (user_id = (select auth.uid()));
create policy "own plans: insert" on public.dive_plans for insert to authenticated with check (user_id = (select auth.uid()));
create policy "own plans: update" on public.dive_plans for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, update on public.dive_plans to authenticated;
