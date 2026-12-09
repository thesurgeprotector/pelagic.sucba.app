# Gear catalog

Reference data about gear models that the Gear Locker autofills from. Dive computers first; other gear kinds later. Species and dive sites get their own tables.

## Where it lives

- Sources (edit these): `scripts/gear-catalog/dive-computers.csv` (one row per model) and `scripts/gear-catalog/brands.json` (warranty and service terms per brand, each with the maker's URL).
- Generated (do not edit by hand): `PelagicKit/Sources/PelagicKit/Resources/GearCatalog.json` (bundled, so autofill works offline) and `supabase/migrations/20261208000100_gear_catalog_seed.sql`. Regenerate with `python3 -I scripts/gear-catalog/make-gear-catalog.py`. A change to the rows after that migration ships goes in a new seed migration (copy the generated insert into a new timestamped file).
- Table: `public.gear_catalog_items` (`supabase/migrations/20261208000000_gear_catalog.sql`), read-only for every client. Locker rows link to it with `gear_items.catalog_item_id` (payload key `catalogItemID`).
- Ids are UUID v5 of `kind|manufacturer|model` (lowercased) in a fixed namespace, so the app, the database and any future platform agree. Swift: `GearCatalog.id(kind:manufacturer:model:)`.

## Rules

- Models and their connection come from `docs/dive-computer-support.md` (libdivecomputer's Bluetooth list, plus Garmin Descent and Suunto Ocean/Nautic, which only export files).
- A warranty or service value is only filled when the maker publishes it, with the URL in `sources`. Unknown stays empty and the app says to check the manual. Checked 2026-12-07: Shearwater, Suunto and Mares 2 years, Garmin 1 year (standard limited warranty). No maker in the list publishes a model-specific service interval, so the Gear Locker's default computer schedule applies.
- Photos: Serge decided (2026-12-07) not to use maker product photos, which are copyrighted. Wrist-worn models show a watch icon and consoles, HUDs and handsets a gauge (Serge, 2026-12-08) until the diver adds their own photo of their unit (`GearLockerItem.photoID`, kept by `PhotoStore`). The `photo_*` columns stay for a future licensed photo, which needs a credit and licence.

## Autofill

`GearCatalogAutofill.apply(_:to:)` sets kind, maker, model and the catalog link; fills the name if empty; sets the warranty only when the catalog knows it; replaces the service schedule only while it is empty or still the suggested default. Serial number, purchase date, notes and service history are never touched.
