-- Regulator sub-categories (Serge, 2026-12-09):
--   set           first and second stage sold together
--   first_stage   first stage on its own
--   second_stage  second stage on its own
--   octopus       alternate air source (octopus or inflator-regulator)
-- Same raw values as GearCatalogItem.Category in PelagicKit.

alter table public.gear_catalog_items
  drop constraint gear_catalog_items_category_valid,
  add constraint gear_catalog_items_category_valid check (
    category is null
    or (kind = 'bcd' and category in ('bcd', 'wing', 'backplate', 'other'))
    or (kind = 'regulator' and category in ('set', 'first_stage', 'second_stage', 'octopus'))
  );
