-- Checks the gear catalog: read-only for clients, readable without signing
-- in, seeded, and linked from locker items. Plain SQL, so any Postgres
-- with the migrations applied can run it:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/gear_catalog_test.sql
--
-- Everything runs in one transaction that is rolled back. A failed check
-- raises an exception naming the rule.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'diver-a@example.com');

create or replace function pg_temp.check(ok boolean, rule text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'FAILED: %', rule; end if;
  raise notice 'ok: %', rule;
end; $$;

-- Seed (as the migration owner).
select pg_temp.check(
  (select count(*) >= 100 from public.gear_catalog_items where kind = 'computer'),
  'the dive computer seed is loaded');

select pg_temp.check(
  (select warranty_months = 24 and connection = 'ble' and jsonb_array_length(sources) > 0
     from public.gear_catalog_items where manufacturer = 'Shearwater' and model = 'Peregrine TX'),
  'a seeded model carries its sourced warranty');

select pg_temp.check(
  not exists (select 1 from public.gear_catalog_items
               where (warranty_months is not null or warranty_lifetime
                      or service_interval_months is not null or service_interval_dives is not null)
                 and jsonb_array_length(sources) = 0),
  'every warranty or service value has a source');

-- BCD sub-categories (Serge, 2026-12-08).
select pg_temp.check(
  (select count(*) >= 100 from public.gear_catalog_items where kind = 'bcd'),
  'the BCD seed is loaded');

select pg_temp.check(
  not exists (select 1 from public.gear_catalog_items where kind = 'bcd' and category is null)
  and (select count(distinct category) = 4 from public.gear_catalog_items where kind = 'bcd'),
  'every seeded BCD has one of the four sub-categories, and all four are used');

select pg_temp.check(
  (select category = 'other' from public.gear_catalog_items where manufacturer = 'Avelo' and model = 'Avelo System'),
  'Avelo (water ballast) is in Other');

select pg_temp.check(
  not exists (select 1 from public.gear_catalog_items where kind = 'computer' and category is not null),
  'dive computers have no sub-category');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category)
  values (gen_random_uuid(), 'bcd', 'Maker (placeholder)', 'Model 3', 'hovercraft');
  raise exception 'FAILED: an unknown sub-category is refused';
exception when check_violation then
  raise notice 'ok: an unknown sub-category is refused';
end $$;

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category)
  values (gen_random_uuid(), 'computer', 'Maker (placeholder)', 'Model 4', 'wing');
  raise exception 'FAILED: a sub-category on another kind is refused';
exception when check_violation then
  raise notice 'ok: a sub-category on another kind is refused';
end $$;

-- Regulator sub-categories (Serge, 2026-12-09).
select pg_temp.check(
  (select count(*) >= 100 from public.gear_catalog_items where kind = 'regulator'),
  'the regulator seed is loaded');

select pg_temp.check(
  not exists (select 1 from public.gear_catalog_items where kind = 'regulator' and category is null)
  and (select count(distinct category) = 4 from public.gear_catalog_items where kind = 'regulator'),
  'every seeded regulator has one of the four sub-categories, and all four are used');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category)
  values (gen_random_uuid(), 'regulator', 'Maker (placeholder)', 'Model 5', 'wing');
  raise exception 'FAILED: a BCD sub-category on a regulator is refused';
exception when check_violation then
  raise notice 'ok: a BCD sub-category on a regulator is refused';
end $$;

-- Tanks (Serge, 2026-12-09).
select pg_temp.check(
  (select count(*) >= 15 from public.gear_catalog_items where kind = 'tank')
  and not exists (select 1 from public.gear_catalog_items where kind = 'tank' and (category is null or cardinality(uses) = 0)),
  'every seeded tank has a material and at least one use');

select pg_temp.check(
  (select water_capacity_liters = 11.1 and working_pressure_bar = 207 and category = 'aluminum'
          and uses @> array['back_gas', 'stage'] and jsonb_array_length(sources) > 0
     from public.gear_catalog_items where manufacturer = 'Catalina' and model = 'S80'),
  'a seeded tank carries its sourced size and pressure');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category, water_capacity_liters)
  values (gen_random_uuid(), 'tank', 'Maker (placeholder)', 'Model 6', 'steel', 12);
  raise exception 'FAILED: a tank size without a source is refused';
exception when check_violation then
  raise notice 'ok: a tank size without a source is refused';
end $$;

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category, uses)
  values (gen_random_uuid(), 'tank', 'Maker (placeholder)', 'Model 7', 'steel', array['snorkel']);
  raise exception 'FAILED: an unknown use is refused';
exception when check_violation then
  raise notice 'ok: an unknown use is refused';
end $$;

-- New tank makers (Serge, 2026-12-09), each with a sourced working pressure.
select pg_temp.check(
  (select count(distinct manufacturer) = 5 from public.gear_catalog_items
    where kind = 'tank' and manufacturer in ('Faber', 'Sherwood', 'Edge', 'XS Sea Pearls', 'Submersible Systems')
      and working_pressure_bar is not null),
  'the new tank makers are seeded with working pressures');

-- Air integration (Serge, 2026-12-09): only with a source.
select pg_temp.check(
  (select count(*) >= 15 from public.gear_catalog_items where kind = 'computer' and air_integration)
  and (select air_integration from public.gear_catalog_items where manufacturer = 'Shearwater' and model = 'Peregrine TX'),
  'air-integrated computers are marked');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, air_integration)
  values (gen_random_uuid(), 'computer', 'Maker (placeholder)', 'Model 8', true);
  raise exception 'FAILED: air integration without a source is refused';
exception when check_violation then
  raise notice 'ok: air integration without a source is refused';
end $$;

-- Suits (Serge, 2026-12-10): every one has a type and a source.
select pg_temp.check(
  (select count(*) >= 100 from public.gear_catalog_items where kind = 'suit')
  and not exists (select 1 from public.gear_catalog_items where kind = 'suit' and (category is null or jsonb_array_length(sources) = 0)),
  'every seeded suit has a type and a source');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category)
  values (gen_random_uuid(), 'suit', 'Maker (placeholder)', 'Model 9', 'steel');
  raise exception 'FAILED: a tank material on a suit is refused';
exception when check_violation then
  raise notice 'ok: a tank material on a suit is refused';
end $$;

-- Camera gear (Serge, 2026-12-10): about ten action camera models, makers
-- only for the other groups, all with a type and a source.
select pg_temp.check(
  (select count(*) >= 10 from public.gear_catalog_items where kind = 'camera' and category = 'action_camera' and not maker_only)
  and (select count(distinct category) = 6 from public.gear_catalog_items where kind = 'camera')
  and not exists (select 1 from public.gear_catalog_items where kind = 'camera' and (category is null or jsonb_array_length(sources) = 0))
  and not exists (select 1 from public.gear_catalog_items where kind = 'camera' and category <> 'action_camera' and not maker_only),
  'camera gear has action camera models, makers for the rest, and sources');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, category)
  values (gen_random_uuid(), 'camera', 'Maker (placeholder)', 'Model 9', 'drysuit');
  raise exception 'FAILED: a suit type on camera gear is refused';
exception when check_violation then
  raise notice 'ok: a suit type on camera gear is refused';
end $$;

-- Masks and fins (Serge, 2026-12-10): at least 25 of each, all sourced.
select pg_temp.check(
  (select count(*) >= 25 from public.gear_catalog_items where kind = 'mask')
  and (select count(*) >= 25 from public.gear_catalog_items where kind = 'fins')
  and not exists (select 1 from public.gear_catalog_items where kind in ('mask', 'fins') and jsonb_array_length(sources) = 0),
  'at least 25 masks and 25 fins, each with a source');

-- Gauges and tech diving gear are kinds too.
insert into public.gear_catalog_items (id, kind, manufacturer, model) values
  (gen_random_uuid(), 'gauge', 'Maker (placeholder)', 'Gauge 1'),
  (gen_random_uuid(), 'tech', 'Maker (placeholder)', 'Rebreather 1');
select pg_temp.check(
  (select count(*) = 2 from public.gear_catalog_items where kind in ('gauge', 'tech')),
  'gauge and tech kinds are accepted');

-- A photo needs a credit and licence.
do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model, photo_path)
  values (gen_random_uuid(), 'computer', 'Maker (placeholder)', 'Model 1', 'x.jpg');
  raise exception 'FAILED: a photo without a licence is refused';
exception when check_violation then
  raise notice 'ok: a photo without a licence is refused';
end $$;

-- Kinds match GearKind.
do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model)
  values (gen_random_uuid(), 'computers', 'Maker (placeholder)', 'Model 2');
  raise exception 'FAILED: an unknown kind is refused';
exception when check_violation then
  raise notice 'ok: an unknown kind is refused';
end $$;

-- Signed out: can read, cannot write.
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select pg_temp.check(
  (select count(*) > 0 from public.gear_catalog_items),
  'anyone can read the catalog without signing in');

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model)
  values (gen_random_uuid(), 'computer', 'Maker (placeholder)', 'Model 3');
  raise exception 'FAILED: anon cannot add to the catalog';
exception when insufficient_privilege then
  raise notice 'ok: anon cannot add to the catalog';
end $$;

-- Signed in as diver A: read only too.
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

do $$
begin
  insert into public.gear_catalog_items (id, kind, manufacturer, model)
  values (gen_random_uuid(), 'computer', 'Maker (placeholder)', 'Model 4');
  raise exception 'FAILED: a diver cannot add to the catalog';
exception when insufficient_privilege then
  raise notice 'ok: a diver cannot add to the catalog';
end $$;

-- Without the privilege the write is refused outright; with it, RLS would
-- match no rows. Either way nothing changes.
do $$ begin
  update public.gear_catalog_items set warranty_months = 1 where manufacturer = 'Shearwater';
exception when insufficient_privilege then null;
end $$;
select pg_temp.check(
  (select bool_and(warranty_months = 24) from public.gear_catalog_items where manufacturer = 'Shearwater'),
  'a diver cannot change the catalog');

do $$ begin
  delete from public.gear_catalog_items where manufacturer = 'Shearwater';
exception when insufficient_privilege then null;
end $$;
select pg_temp.check(
  (select count(*) > 0 from public.gear_catalog_items where manufacturer = 'Shearwater'),
  'a diver cannot delete from the catalog');

-- Locker items link to the catalog from the payload.
insert into public.gear_items (id, modified_at, payload)
select '20000000-0000-0000-0000-000000000001', '2026-03-14T09:00:00.000Z',
       jsonb_build_object('kind', 'computer', 'name', 'My Peregrine', 'catalogItemID', c.id::text)
  from public.gear_catalog_items c where c.manufacturer = 'Shearwater' and c.model = 'Peregrine TX';
select pg_temp.check(
  (select g.catalog_item_id = c.id
     from public.gear_items g, public.gear_catalog_items c
    where g.id = '20000000-0000-0000-0000-000000000001' and c.manufacturer = 'Shearwater' and c.model = 'Peregrine TX'),
  'a locker item links to its catalog model');

insert into public.gear_items (id, modified_at, payload) values
  ('20000000-0000-0000-0000-000000000002', '2026-03-14T09:00:00.000Z',
   '{"kind":"computer","name":"Unknown","catalogItemID":"00000000-0000-0000-0000-0000000000ff"}'),
  ('20000000-0000-0000-0000-000000000003', '2026-03-14T09:00:00.000Z',
   '{"kind":"computer","name":"Garbled","catalogItemID":"not a uuid"}');
select pg_temp.check(
  (select bool_and(catalog_item_id is null and name is not null) from public.gear_items
    where id in ('20000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000003')),
  'an unknown or unreadable catalog id saves the item without a link');

rollback;
