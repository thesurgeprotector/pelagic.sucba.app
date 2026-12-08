-- Gear catalog sub-categories, BCDs first (Serge, 2026-12-08):
--   bcd       all-in-one BCD (jacket, back-inflate, hybrid)
--   wing      wing, or a wing sold as a system with its plate and harness
--   backplate backplate or harness on its own
--   other     anything else that holds you up: water ballast (Avelo),
--             sidemount rigs
-- Same raw values as GearCatalogItem.Category in PelagicKit. Null for kinds
-- without sub-categories (dive computers). The app groups the picker by it.

alter table public.gear_catalog_items
  add column category text,
  add constraint gear_catalog_items_category_valid check (
    category is null
    or (kind = 'bcd' and category in ('bcd', 'wing', 'backplate', 'other'))
  );

drop index if exists public.gear_catalog_items_kind_idx;
create index gear_catalog_items_kind_idx on public.gear_catalog_items (kind, category, manufacturer, model);
