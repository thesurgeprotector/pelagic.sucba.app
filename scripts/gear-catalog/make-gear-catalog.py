# Builds the gear catalog from the hand-kept sources in this folder:
#   dive-computers.csv  one row per model (manufacturer, model, aliases, form_factor, connection,
#                       air_integration = "yes" when the maker lists it as working
#                       with a wireless tank transmitter, with the source; blank = unknown)
#   bcds.csv            one row per model (manufacturer, model, aliases, category, source)
#   Any CSV can have a "seed" column: a migration timestamp for rows added
#   after the kind's seed was applied (written to <seed>_gear_catalog_<kind>_additions_seed.sql).
#   regulators.csv      one row per model (manufacturer, model, aliases, category)
#   suits.csv           one row per model (manufacturer, model, aliases, category, source)
#   cameras.csv         one row per model or maker (manufacturer, model, aliases, category,
#                       maker_only = "yes" for a maker listed without models, source)
#   masks.csv, fins.csv one row per model (manufacturer, model, aliases, source)
#   tanks.csv           one row per model (..., category = material, uses,
#                       water capacity, working pressure, source of the sizes)
#   brands.json         facts that hold for a whole brand, per kind of gear
#                       (warranty, service), each with a source
#
# Writes:
#   PelagicKit/Sources/PelagicKit/Resources/GearCatalog.json       bundled in the app (offline autofill)
#   supabase/migrations/20261208000100_gear_catalog_seed.sql       dive computers for Supabase
#   supabase/migrations/20261208000300_gear_catalog_bcd_seed.sql   BCDs, wings, backplates, other
#   supabase/migrations/20261208000500_gear_catalog_regulator_seed.sql   regulators
#   supabase/migrations/20261209000100_gear_catalog_tank_seed.sql        tanks
#   supabase/migrations/20261210000100_gear_catalog_air_integration_seed.sql   computers with air integration
#   supabase/migrations/20261210000300_gear_catalog_suit_seed.sql        suits
#   supabase/migrations/20261210000500_gear_catalog_camera_seed.sql      camera gear
#   supabase/migrations/20261210000700_gear_catalog_mask_fins_seed.sql   masks and fins
#
# Run from the repository root:
#   python3 -I scripts/gear-catalog/make-gear-catalog.py
#
# Ids are UUID v5 of "kind|manufacturer|model" (lowercased) in NAMESPACE below,
# so the app bundle and the database always agree and re-running never
# changes an id. Renaming a model changes its id: add the old name to
# aliases instead, unless the model was entered wrong.
#
# Model names and connections come from docs/dive-computer-support.md
# (libdivecomputer's BLE list, plus Garmin Descent and Suunto Ocean/Nautic,
# which have no direct protocol). Never add a warranty or service value
# without a source from the maker.
import csv, json, os, sys, uuid

NAMESPACE = uuid.UUID("6f1d3c2e-8b4a-5e9f-a1c7-3d2b0e4f5a61")
VERIFIED_ON = "2026-12-07"
# When per-row sources (tank sizes and pressures) were checked.
VERIFIED_ON_ROWS = "2026-12-09"
FORM_FACTORS = {"wrist", "watch", "console", "hud", "handset"}
CONNECTIONS = {"ble", "cable", "file", "none"}
# BCD sub-categories (Serge, 2026-12-08): all-in-one BCDs, wings, backplates
# (and harnesses), and other (water ballast such as Avelo, sidemount rigs).
# Regulator sub-categories (Serge, 2026-12-09): sets (first + second
# stage), first stages, second stages, and octopuses (alternate air).
CATEGORIES = {
    "bcd": {"bcd", "wing", "backplate", "other"},
    "regulator": {"set", "first_stage", "second_stage", "octopus"},
    # Tanks (Serge, 2026-12-09): material, then use, then maker, then model.
    "tank": {"aluminum", "steel", "composite"},
    # Suits (Serge, 2026-12-10): type, then maker, then model. Thickness
    # is a field on the diver's own suit, not a catalog level.
    "suit": {"wetsuit", "semi_dry", "drysuit", "shorty"},
    # Camera gear (Serge, 2026-12-10): action cameras list their main
    # models; cameras, phones, housings, lighting and accessories list
    # makers only and the diver types the model.
    "camera": {"action_camera", "camera", "smartphone", "housing", "lighting", "accessory"},
}
# The stored model of a maker-only row, per category so a maker can be
# listed in several (SeaLife makes cameras, housings and lights). The app
# never shows it.
def any_model(category):
    return f"Any model ({category})"
# What a tank is used for. A model can have more than one, and the picker
# lists it under each. Our grouping by size and type, not a maker's claim.
USES = {"back_gas", "stage", "pony"}

# One CSV per kind, and the seed migration its rows go to. A kind's seed
# only lists the columns that existed when its migration was written.
SOURCES = [
    ("computer", "dive-computers.csv", "supabase/migrations/20261208000100_gear_catalog_seed.sql", "dive computers", []),
    ("bcd", "bcds.csv", "supabase/migrations/20261208000300_gear_catalog_bcd_seed.sql", "BCDs, wings, backplates and other buoyancy systems", ["category"]),
    ("regulator", "regulators.csv", "supabase/migrations/20261208000500_gear_catalog_regulator_seed.sql", "regulator sets, first stages, second stages and octopuses", ["category"]),
    ("suit", "suits.csv", "supabase/migrations/20261210000300_gear_catalog_suit_seed.sql", "suits (wetsuits, semi-drys, drysuits, shorties and skins)", ["category"]),
    ("camera", "cameras.csv", "supabase/migrations/20261210000500_gear_catalog_camera_seed.sql", "camera gear (action cameras; makers of cameras, phones, housings, lighting and accessories)", ["category", "maker_only"]),
    ("mask", "masks.csv", "supabase/migrations/20261210000700_gear_catalog_mask_fins_seed.sql", "masks", []),
    ("fins", "fins.csv", "supabase/migrations/20261210000700_gear_catalog_mask_fins_seed.sql", "fins", []),
    ("tank", "tanks.csv", "supabase/migrations/20261209000100_gear_catalog_tank_seed.sql", "tanks (cylinders)", ["category", "uses", "water_capacity_liters", "working_pressure_bar"]),
]

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))


def item_id(kind, manufacturer, model):
    return str(uuid.uuid5(NAMESPACE, f"{kind}|{manufacturer}|{model}".lower()))


def load():
    brands = json.load(open(os.path.join(here, "brands.json"), encoding="utf-8"))
    brands.pop("_comment", None)
    items = []
    for kind, filename, _, _, _ in SOURCES:
        with open(os.path.join(here, filename), encoding="utf-8", newline="") as f:
            for row in csv.DictReader(f):
                item = make_item(kind, row, brands.get(kind, {}))
                # Rows added after a kind's seed migration was applied name
                # their own migration (column "seed", a timestamp), since
                # an applied migration is never edited.
                seed = (row.get("seed") or "").strip()
                if seed:
                    assert seed.isdigit() and len(seed) == 14, (item["model"], seed)
                    item["_seed"] = seed
                items.append(item)
    ids = [i["id"] for i in items]
    assert len(ids) == len(set(ids)), "duplicate model"
    items.sort(key=lambda i: (i["kind"], i["manufacturer"].casefold(), i["model"].casefold()))
    return items


def make_item(kind, row, brands):
    manufacturer, model = row["manufacturer"].strip(), (row.get("model") or "").strip()
    maker_only = (row.get("maker_only") or "").strip().lower()
    assert maker_only in ("", "yes"), (manufacturer, maker_only)
    if maker_only:
        assert not model, f"{manufacturer}: a maker-only row has no model"
        assert (row.get("source") or "").strip(), f"{manufacturer}: a maker-only row needs a source"
        model = any_model((row.get("category") or "").strip())
    assert manufacturer and model, row
    assert kind not in ("camera", "mask", "fins") or (row.get("source") or "").strip(), f"{manufacturer} {model}: needs a source"
    form = (row.get("form_factor") or "").strip() or None
    connection = (row.get("connection") or "").strip() or None
    category = (row.get("category") or "").strip() or None
    assert form is None or form in FORM_FACTORS, (model, form)
    assert connection is None or connection in CONNECTIONS, (model, connection)
    assert category is None or category in CATEGORIES.get(kind, set()), (model, category)
    assert kind not in CATEGORIES or category, f"{manufacturer} {model}: every {kind} needs a category"
    uses = [u.strip() for u in (row.get("uses") or "").split("|") if u.strip()]
    assert all(u in USES for u in uses), (model, uses)
    assert kind != "tank" or uses, f"{manufacturer} {model}: every tank needs a use"
    capacity = float(row["water_capacity_liters"]) if (row.get("water_capacity_liters") or "").strip() else None
    pressure = float(row["working_pressure_bar"]) if (row.get("working_pressure_bar") or "").strip() else None
    air = (row.get("air_integration") or "").strip().lower()
    assert air in ("", "yes"), (model, air)
    air_source = (row.get("air_integration_source") or "").strip() or None
    assert not air or air_source, f"{manufacturer} {model}: air integration needs a source"
    row_source = (row.get("source") or "").strip()
    assert not (capacity or pressure) or row_source, f"{manufacturer} {model}: a size or pressure needs a source"
    brand = brands.get(manufacturer, {})
    item = {
        "id": item_id(kind, manufacturer, model),
        "kind": kind,
        "manufacturer": manufacturer,
        "model": model,
        "aliases": [a.strip() for a in (row.get("aliases") or "").split("|") if a.strip()],
        "category": category,
        "uses": uses or None,
        "waterCapacityLiters": capacity,
        "workingPressureBar": pressure,
        "formFactor": form,
        "airIntegration": True if air else None,
        "airIntegrationSource": air_source if air else None,
        "connection": connection,
        "warrantyMonths": brand.get("warranty_months"),
        "warrantyLifetime": bool(brand.get("warranty_lifetime", False)),
        "serviceTitle": brand.get("service_title"),
        "serviceIntervalMonths": brand.get("service_interval_months"),
        "serviceIntervalDives": brand.get("service_interval_dives"),
        "notes": brand.get("notes"),
        "photo": None,
        # A row's source can list several URLs separated by "|" (e.g. size from one page, pressure from another).
        "sources": brand.get("sources", []) + [u for u in (s.strip() for s in row_source.split("|")) if u and u not in brand.get("sources", [])],
        "verifiedOn": (row.get("verified_on") or "").strip() or (VERIFIED_ON_ROWS if row_source else (VERIFIED_ON if brand.get("sources") else None)),
        "isPlaceholder": False,
        "makerOnly": True if maker_only else None,
    }
    has_fact = item["warrantyMonths"] or item["warrantyLifetime"] or item["serviceIntervalMonths"] or item["serviceIntervalDives"]
    assert not has_fact or item["sources"], f"{manufacturer}: a warranty or service value needs a source"
    return {k: v for k, v in item.items() if v is not None}


def sql_text(value):
    if value is None:
        return "null"
    return "'" + str(value).replace("'", "''") + "'"


def sql_array(values):
    return "array[" + ", ".join(sql_text(v) for v in values) + "]::text[]" if values else "'{}'::text[]"


def sql_number(value):
    return "null" if value is None else repr(float(value))


def write_sql(items, path, label, extra_cols):
    cols = ["id", "kind", "manufacturer", "model", "aliases", "form_factor", "connection",
            "warranty_months", "warranty_lifetime", "service_title", "service_interval_months",
            "service_interval_dives", "notes", "sources", "verified_on", "is_placeholder"]
    for n, col in enumerate(extra_cols):
        cols.insert(5 + n, col)
    rows = []
    for i in items:
        values = [
            sql_text(i["id"]), sql_text(i["kind"]), sql_text(i["manufacturer"]), sql_text(i["model"]),
            sql_array(i.get("aliases", [])), sql_text(i.get("formFactor")), sql_text(i.get("connection")),
            str(i["warrantyMonths"]) if "warrantyMonths" in i else "null",
            "true" if i.get("warrantyLifetime") else "false",
            sql_text(i.get("serviceTitle")),
            str(i["serviceIntervalMonths"]) if "serviceIntervalMonths" in i else "null",
            str(i["serviceIntervalDives"]) if "serviceIntervalDives" in i else "null",
            sql_text(i.get("notes")),
            sql_text(json.dumps(i.get("sources", []))) + "::jsonb",
            sql_text(i.get("verifiedOn")), "false",
        ]
        extra = {
            "category": sql_text(i.get("category")),
            "uses": sql_array(i.get("uses", [])),
            "water_capacity_liters": sql_number(i.get("waterCapacityLiters")),
            "working_pressure_bar": sql_number(i.get("workingPressureBar")),
            "maker_only": "true" if i.get("makerOnly") else "false",
        }
        for n, col in enumerate(extra_cols):
            values.insert(5 + n, extra[col])
        rows.append("  (" + ", ".join(values) + ")")
    update = ", ".join(f"{c} = excluded.{c}" for c in cols[1:])
    with open(path, "w", encoding="utf-8") as f:
        f.write(f"-- Gear catalog seed: {label}.\n")
        f.write("-- GENERATED by scripts/gear-catalog/make-gear-catalog.py from the CSV and\n")
        f.write("-- brands.json next to it. Do not edit by hand; edit the sources and re-run.\n\n")
        f.write(f"insert into public.gear_catalog_items ({', '.join(cols)}) values\n")
        f.write(",\n".join(rows))
        f.write(f"\non conflict (id) do update set {update}, updated_at = now();\n")


def write_air_integration(items, path):
    rows = [i for i in items if i.get("airIntegration")]
    with open(path, "w", encoding="utf-8") as f:
        f.write("-- Gear catalog: dive computers the maker lists as working with a wireless\n")
        f.write("-- tank-pressure transmitter (air integration), each with its source.\n")
        f.write("-- GENERATED by scripts/gear-catalog/make-gear-catalog.py from dive-computers.csv.\n")
        f.write("-- Do not edit by hand; edit the CSV and re-run.\n\n")
        for i in rows:
            f.write(f"update public.gear_catalog_items set air_integration = true, air_integration_source = {sql_text(i['airIntegrationSource'])}, updated_at = now() where id = {sql_text(i['id'])};\n")


def main():
    items = load()
    out = os.path.join(root, "PelagicKit/Sources/PelagicKit/Resources/GearCatalog.json")
    with open(out, "w", encoding="utf-8") as f:
        public = [{k: v for k, v in i.items() if not k.startswith("_")} for i in items]
        json.dump({"version": 1, "items": public}, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    # Kinds can share a seed file (masks and fins); their labels are joined.
    seeds = {}
    for kind, _, path, label, extra_cols in SOURCES:
        seed = seeds.setdefault(path, {"kinds": [], "labels": [], "cols": extra_cols})
        assert seed["cols"] == extra_cols, path
        seed["kinds"].append(kind)
        seed["labels"].append(label)
    for path, seed in seeds.items():
        write_sql([i for i in items if i["kind"] in seed["kinds"] and "_seed" not in i], os.path.join(root, path), " and ".join(seed["labels"]), seed["cols"])
    for kind, _, _, label, extra_cols in SOURCES:
        for stamp in sorted({i["_seed"] for i in items if i["kind"] == kind and "_seed" in i}):
            rows = [i for i in items if i["kind"] == kind and i.get("_seed") == stamp]
            write_sql(rows, os.path.join(root, f"supabase/migrations/{stamp}_gear_catalog_{kind}_additions_seed.sql"), f"more {label}", extra_cols)
    write_air_integration(items, os.path.join(root, "supabase/migrations/20261210000100_gear_catalog_air_integration_seed.sql"))
    print(len(items), "items")


if __name__ == "__main__":
    sys.exit(main())
