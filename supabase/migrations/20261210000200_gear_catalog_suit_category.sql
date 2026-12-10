-- Suits in the gear catalog (Serge, 2026-12-10): the picker groups them by
-- type, then maker, then model. Thickness is a field on the diver's own
-- suit, not a catalog column.
--
--   category  wetsuit | semi_dry | drysuit | shorty (shorties and skins)
-- Same raw values as GearCatalogItem.Category in PelagicKit.

alter table public.gear_catalog_items
  drop constraint gear_catalog_items_category_valid,
  add constraint gear_catalog_items_category_valid check (
    category is null
    or (kind = 'bcd' and category in ('bcd', 'wing', 'backplate', 'other'))
    or (kind = 'regulator' and category in ('set', 'first_stage', 'second_stage', 'octopus'))
    or (kind = 'tank' and category in ('aluminum', 'steel', 'composite'))
    or (kind = 'suit' and category in ('wetsuit', 'semi_dry', 'drysuit', 'shorty'))
  );
