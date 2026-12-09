-- Air integration and new gear kinds (Serge, 2026-12-09).
--
--   air_integration         true when the maker lists the dive computer as
--                           working with a wireless tank-pressure transmitter.
--                           Null means unknown, never "no".
--   air_integration_source  where that comes from (required when true).
--
-- The kind check also gains 'gauge' (depth and pressure gauges, AI
-- transmitters) and 'tech' (rebreathers and other tech diving gear), the same
-- raw values as GearKind in PelagicKit. Neither has catalog rows yet.

alter table public.gear_catalog_items
  add column air_integration boolean,
  add column air_integration_source text,
  add constraint gear_catalog_items_air_integration_sourced check (
    air_integration is not true or coalesce(air_integration_source, '') <> ''
  ),
  drop constraint gear_catalog_items_kind_check,
  add constraint gear_catalog_items_kind_check check (
    kind in ('computer', 'bcd', 'regulator', 'tank', 'suit', 'camera', 'gauge', 'tech', 'other')
  );
