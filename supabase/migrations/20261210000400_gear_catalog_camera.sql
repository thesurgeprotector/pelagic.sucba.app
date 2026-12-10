-- Camera gear in the gear catalog (Serge, 2026-12-10). The picker groups it:
--
--   category  action_camera | camera | smartphone | housing | lighting | accessory
--
-- Action cameras list their main models. The other groups list makers only
-- (maker_only = true): picking one fills the maker and the diver types the
-- model. A maker-only row stores "Any model (<category>)" as its model so the
-- (kind, manufacturer, model) key stays unique; apps never show it.
-- Same raw values as GearCatalogItem.Category in PelagicKit.

alter table public.gear_catalog_items
  add column maker_only boolean not null default false,
  drop constraint gear_catalog_items_category_valid,
  add constraint gear_catalog_items_category_valid check (
    category is null
    or (kind = 'bcd' and category in ('bcd', 'wing', 'backplate', 'other'))
    or (kind = 'regulator' and category in ('set', 'first_stage', 'second_stage', 'octopus'))
    or (kind = 'tank' and category in ('aluminum', 'steel', 'composite'))
    or (kind = 'suit' and category in ('wetsuit', 'semi_dry', 'drysuit', 'shorty'))
    or (kind = 'camera' and category in ('action_camera', 'camera', 'smartphone', 'housing', 'lighting', 'accessory'))
  );
