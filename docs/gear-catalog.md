# Gear catalog

Reference data about gear models that the Gear Locker autofills from. Dive computers, BCDs, regulators and tanks so far; other gear kinds later. Species and dive sites get their own tables.

## Where it lives

- Sources (edit these): `scripts/gear-catalog/dive-computers.csv`, `bcds.csv`, `regulators.csv` and `tanks.csv` (one row per model), and `scripts/gear-catalog/brands.json` (warranty and service terms per kind of gear and brand, each with the maker's URL; a computer warranty says nothing about the same maker's BCDs).
- Generated (do not edit by hand): `PelagicKit/Sources/PelagicKit/Resources/GearCatalog.json` (bundled, so autofill works offline), `supabase/migrations/20261208000100_gear_catalog_seed.sql` (computers) , `supabase/migrations/20261208000300_gear_catalog_bcd_seed.sql` (BCDs) , `supabase/migrations/20261208000500_gear_catalog_regulator_seed.sql` (regulators) and `supabase/migrations/20261209000100_gear_catalog_tank_seed.sql` (tanks). Regenerate with `python3 -I scripts/gear-catalog/make-gear-catalog.py`. A change to the rows after that migration ships goes in a new seed migration: give the new rows a `seed` column naming a new migration timestamp, and the generator writes them to `<seed>_gear_catalog_<kind>_additions_seed.sql` instead of the kind's original seed.
- Table: `public.gear_catalog_items` (`supabase/migrations/20261208000000_gear_catalog.sql`), read-only for every client. Locker rows link to it with `gear_items.catalog_item_id` (payload key `catalogItemID`).
- Ids are UUID v5 of `kind|manufacturer|model` (lowercased) in a fixed namespace, so the app, the database and any future platform agree. Swift: `GearCatalog.id(kind:manufacturer:model:)`.

## BCD sub-categories

Serge (2026-12-08): BCDs are grouped in the picker by `category` (`GearCatalogItem.Category`, column added in `20261208000200_gear_catalog_category.sql`), each section opening and closing, with one search across them. Inside every kind (computers too), each maker is a row that opens to show its models (Serge, 2026-12-09); search results start open:

- `bcd`: all-in-one BCD (jacket, back-inflate, hybrid).
- `wing`: a wing, or a wing sold as a system with its plate and harness (Halcyon Eclipse, Hollis ST Elite System, xDeep NX Zen).
- `backplate`: a backplate or harness on its own. Starts with no service schedule (no bladder or inflator).
- `other`: water ballast (Avelo, now sold by Shearwater as the Jetpack) and sidemount rigs (our call; Serge only placed Avelo).

Model names were checked on maker and dealer listings (scubapro.johnsonoutdoors.com, scuba.com, diverite.com, dirdirect.com, shearwater.com) on 2026-12-08; older models divers still own are kept. No BCD warranty is filled yet: none was checked against a maker's page.

## Regulator sub-categories

Serge (2026-12-09): Sets (first + second stage, named "first/second", e.g. MK25 EVO/S620 Ti), First stages, Second stages and Octopus (alternate air sources, including inflator-regulators such as the Scubapro Air2). Allowed values are widened in `20261208000400_gear_catalog_regulator_category.sql`. Model names were checked on scuba.com listings and halcyon.net on 2026-12-09. No regulator warranties yet.

## Tanks

Serge (2026-12-09): material (Aluminum, Steel, Composite, the `category`), then use (Back gas, Stage & deco, Pony & bailout, the `uses` array), then maker, then model. A tank with several uses is listed under each; the uses are our grouping by size and type, not a maker's claim. Each row's water capacity and working pressure come from the URL in its `source` column (maker spec pages for Catalina and Luxfer, dealer spec pages for Faber), checked 2026-12-09; a blank means the source didn't give it. Columns added in `20261209000000_gear_catalog_tanks.sql`, which also refuses a size without a source. Luxfer's spec page lists EU models only, so those rows say "(EU)". `GearCatalogItem.tankSpec` turns a row into a dive's `TankSpec`.

## Rules

- Models and their connection come from `docs/dive-computer-support.md` (libdivecomputer's Bluetooth list, plus Garmin Descent and Suunto Ocean/Nautic, which only export files).
- A warranty or service value is only filled when the maker publishes it, with the URL in `sources`. Unknown stays empty and the app says to check the manual. Checked 2026-12-07: Shearwater, Suunto and Mares 2 years, Garmin 1 year (standard limited warranty). No maker in the list publishes a model-specific service interval, so the Gear Locker's default computer schedule applies.
- Photos: Serge decided (2026-12-07) not to use maker product photos, which are copyrighted. Wrist-worn models show a watch icon and consoles, HUDs and handsets a gauge (Serge, 2026-12-08) until the diver adds their own photo of their unit (`GearLockerItem.photoID`, kept by `PhotoStore`). The `photo_*` columns stay for a future licensed photo, which needs a credit and licence.

## Autofill

`GearCatalogAutofill.apply(_:to:)` sets kind, maker, model and the catalog link; fills the name if empty; sets the warranty only when the catalog knows it; replaces the service schedule only while it is empty or still the suggested default. Serial number, purchase date, notes and service history are never touched.

## Tank details, gas, gauges and tech gear (Serge, 2026-12-09)

- **New tank makers:** Sherwood, Edge, XS Sea Pearls and Submersible Systems (Spare Air), plus Faber HP117 and HP133 pressures, each with its source in `tanks.csv`. Sherwood sells Luxfer and Catalina cylinders under its name; XS Sea Pearls sizes come from the Metal Impact spec sheet XS Scuba publishes. Spare Air's published size is gas volume, so its water capacity is left blank. Edge's dealer page gives 3000 psi; we store 207 bar (the same pressure). None of these five sell their own steel or composite cylinders that we could find (XS Scuba's steel tanks are Faber, listed under Faber with XS aliases). Steel also has Faber's FX15/FX23 and EU 300 bar range, Vítkovice and Eurocylinder (from a European dealer's listings), and Worthington's X-series and LP range (out of production but still widely used, from Worthington's spec sheet) plus a Worthington 12 L 300 bar sold in Europe; composite has Luxfer S85W and S106W.
- **Locker item specs** (`GearSpecs`, stored with the item's details and synced in the payload): icon color for every item; tanks have valve (K default, H, Y), DIN or yoke (DIN default in the EU, yoke elsewhere, from the phone's region), DIN/yoke adaptor, working pressure and water capacity (filled from the catalog, editable), alloy code, hydrostatic test number, a label, nitrox (icon turns green unless the diver picks a color), tech gas rows (oxygen, nitrogen, helium, argon, hydrogen) and max operating depth. Regulators have DIN or yoke and the adaptor switch.
- **Max operating depth** = (ppO2 limit ÷ FO2 − 1) × 10 m (10 m of sea water taken as 1 bar), from the oxygen percentage when the tank is nitrox or has tech gas; otherwise typed by the diver. The ppO2 limit defaults to 1.4 bar.
- **Air integration:** computers the maker lists as working with a wireless tank transmitter have `air_integration = true` with a source (Shearwater, Garmin, Suunto so far); null means unknown, so the toggle still shows for those. Turning it on for a computer or regulator adds an AI transmitter under Gauges and links the computer, the regulator (optional) and the transmitter (`AirIntegration.updates`). Turning it off keeps the transmitter but unlinks it.
- **New kinds:** `gauge` (sub-types depth, pressure, depth and pressure combo, AI transmitter, other) and `tech` (rebreathers and other tech diving gear, entered by hand). No catalog rows or suggested service schedules for either yet.

## Suits (Serge, 2026-12-10)

- The picker groups suits by type (Wetsuits, Semi-dry, Drysuits, Shorties & skins; raw values `wetsuit`, `semi_dry`, `drysuit`, `shorty`), then maker, then model. Thickness is a field on the diver's own suit, since most models come in several.
- `suits.csv` lists 120 models from 28 makers (Akona, Apeks, Aqualung, Bare, Cressi, DUI, Dynamic Nord, Fourth Element, Henderson, Hollis, Hyperflex, IST Sports, Mares, Northern Diver, O'Neill, O'Three, Otter, Phantom Aquatics, Pinnacle, Santi, Scubapro, Seac, Seasoft, Seavenger, Sherwood, Ursuit, Waterproof and XS Scuba), each with the maker's, a dealer's or a review page (ScubaLab, DIVER, scuba.com lists) as its source. Expanded 2026-12-10 at Serge's ask to roughly the ten best-known makers per suit type. Undergarments, hoods, gloves, boots and spearfishing two-pieces are left out.
- Locker suits have type (filled from the model), thickness, size, and for drysuits the shell (trilaminate, neoprene, crushed neoprene, rubber) and seals (latex, silicone, neoprene, mixed). Only drysuits start with a service schedule.
- Migrations: 20261210000200 (suit categories) and 20261210000300 (seed).

## Camera gear (Serge, 2026-12-10)

- The picker groups camera gear as Action cameras, Cameras, Smartphones, Housings, Lighting (strobes and video lights) and Accessories (trays, arms, wet lenses, ports, filters, other); raw values `action_camera`, `camera`, `smartphone`, `housing`, `lighting`, `accessory`.
- Action cameras list about ten main models (GoPro, Insta360, DJI, SeaLife), each sourced from a 2025–2026 review roundup. The other groups list **makers only** (`maker_only`): picking one fills the maker and the type, and the diver types the model. Serge asked not to go deep on regular cameras. Maker-only rows store `Any model (<category>)` as their model so the unique key holds; apps never show it.
- Housing, lighting and accessory makers come from dealer category pages (Backscatter, B&H) and a ScubaLab phone-housing roundup (DiveVolk). Camera and phone makers link to the maker's own site.
- Locker camera gear has a type, and housings, lights and accessories can be linked to a camera (`GearSpecs.cameraID`, optional). A camera lists what's linked to it. A phone in a dive case is the camera, the case its housing. No service schedule yet.
- Migrations: 20261210000400 (camera categories, `maker_only` column) and 20261210000500 (seed).

## Masks, fins and other gear (Serge, 2026-12-10)

- Masks (40 models, 19 makers) and fins (27 models, 15 makers) list makers, each with their main models, no sub-categories. Sources are ScubaLab roundups (single-lens and dual-lens masks, 2024 fins, tec-style fins) and DiveIn's mask and fin guides, plus Scubapro's own pages for the Go Sport fin and Frameless mask (Serge's own gear). A snorkel is an add-on on the diver's own mask (toggle plus typed maker and model), not a catalog row. Icons: a mask; two fins.
- Tech Diving stays free entry; its icon is two tanks side by side.
- Other gear has sub-categories Protection (boots, hoods, gloves), Dive Lights, Safety (SMBs, reels and spools, compass, first aid), Tools (knives, repair kits), Scooters (DPVs), Bags & Travel and Other, and divers can add their own (`GearSpecs.otherCategory`, the raw value or the typed name). No catalog rows for these.
- Migrations: 20261210000600 (mask and fins kinds) and 20261210000700 (seed).

## OMS wings and backplates (2026-12-10)

- Serge dives an OMS Performance mono wing and an OMS backplate and harness. 8 OMS rows added to `bcds.csv` (4 wings, 4 backplates and harnesses), each with a retailer source and `verified_on`; `seed` = 20261210000800, so they ship in `20261210000800_gear_catalog_bcd_additions_seed.sql`.
- No current OMS all-in-one (jacket) BCD was found on the sources checked, so none is listed.

## Regulator parts (2026-12-10)

- `GearSpecs.regulatorPart` (set, first stage, second stage, octopus) comes from the catalog category or the editor. DIN/yoke, the adaptor and air integration apply only to first stages and sets.
- A second stage or octopus can be attached to a first stage or a set (`GearSpecs.attachedToID`). Attached parts count the dives of what they're attached to for usage and service.

## Purchased from, shops and backup (2026-12-10)

- `GearSpecs.purchasedFrom` is a `DiveShop` found with Apple Maps search (or typed). Saving gear adds it to the profile's `shops` ("My Shops and Dive Centers"), which also collects every dive's operator name. Shops are never drawn on the main dive map.
- Backup is one JSON file (`Backup`, version 1): profile, profile photo, dives and gear locker. Restore matches by id, adds new items, replaces existing ones with the backup's copy and deletes nothing. Dive photo and video files are not in it yet.

## Gear that dives together (2026-12-10)

- `GearKits` decides which dives an item was on: its own linked dives plus the dives of what it follows, less dives the diver unticked (`GearSpecs.skippedDiveIDs`). Followed: a second stage or octopus its first stage or set, a wing its backplate (or the reverse), other gear its BCD (all `attachedToID`), camera housings, lights and accessories their camera (`cameraID`), an AI transmitter its regulator (`transmitterRegulatorID`). Chains follow through; loops stop.
- Usage counts and service reminders use it. "Add Gear to Dives" starts from these dives; unticking a followed dive records a skip, ticking a new one links it.
- BCD locker items carry `GearSpecs.bcdPart` (from the catalog category, or set by hand). A transmitter with no maker takes its computer's maker.
