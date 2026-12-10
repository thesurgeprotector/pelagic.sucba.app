-- Masks and fins in the gear catalog (Serge, 2026-12-10): makers, each with
-- their main models, no sub-categories. A snorkel is an add-on to the
-- diver's own mask (typed by hand), not a catalog row.
-- Same raw values as GearKind in PelagicKit.

alter table public.gear_catalog_items
  drop constraint gear_catalog_items_kind_check,
  add constraint gear_catalog_items_kind_check check (
    kind in ('computer', 'bcd', 'regulator', 'tank', 'suit', 'mask', 'fins', 'camera', 'gauge', 'tech', 'other')
  );
