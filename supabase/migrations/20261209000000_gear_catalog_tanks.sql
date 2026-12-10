-- Tanks in the gear catalog (Serge, 2026-12-09): the picker groups them by
-- material (category), then by use, then maker, then model.
--
--   category  aluminum | steel | composite
--   uses      back_gas | stage | pony; a model can have more than one and
--             is listed under each. This is our grouping by size and type,
--             not a maker's claim.
--   water_capacity_liters, working_pressure_bar: from the maker's or a
--             dealer's spec, with the URL in sources. Null when unknown.
-- Same raw values as GearCatalogItem.Category and .Use in PelagicKit.

alter table public.gear_catalog_items
  add column uses text[] not null default '{}'
    check (uses <@ array['back_gas', 'stage', 'pony']::text[]),
  add column water_capacity_liters numeric check (water_capacity_liters > 0),
  add column working_pressure_bar numeric check (working_pressure_bar > 0),
  drop constraint gear_catalog_items_category_valid,
  add constraint gear_catalog_items_category_valid check (
    category is null
    or (kind = 'bcd' and category in ('bcd', 'wing', 'backplate', 'other'))
    or (kind = 'regulator' and category in ('set', 'first_stage', 'second_stage', 'octopus'))
    or (kind = 'tank' and category in ('aluminum', 'steel', 'composite'))
  ),
  add constraint gear_catalog_items_specs_sourced check (
    (water_capacity_liters is null and working_pressure_bar is null) or jsonb_array_length(sources) > 0
  );
