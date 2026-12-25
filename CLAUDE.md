# CLAUDE.md

Guidance for every Claude session working on this repository. Read it fully before writing code. If a request conflicts with a rule here, say so and ask before going ahead.

## What we are building

A scuba dive log app. **Working name: Pelagic.** The name may change, so the display name lives in exactly one place: `APP_DISPLAY_NAME` in `Config/Brand.xcconfig`. Code reads it through `Brand.appName` (and the paid tier through `Brand.proName`). Never hard-code the display name in Swift, strings, assets or copy. Code identifiers (`Pelagic` target, `PelagicKit`, `PelagicTests`) are internal code names and do not need to change with the brand.

### Product vision

A dive log that feels as good as Slopes does for skiing: beautiful, fast, effortless to log, fun to share. Today's dive log apps feel dated or half-finished. Ours should feel like a premium consumer app, not a spreadsheet.

### Pillars

1. **Effortless logging.** Logging a dive by hand takes under a minute. Importing from other apps and dive computers takes zero typing.
2. **Every dive is a rich page:** site and map, the full profile chart (depth, time, tank pressure, temperature), gear used, photos, species seen, buddies, notes.
3. **Social:** friends in the app, shared trips where everyone logs their own dives, buddy tagging, and share cards for Instagram and Stories.
4. **Dive site registry**, like Slopes' resort pages. It grows site by site; users can submit sites for review.
5. **Gear locker** that tracks use and says when each item needs service, cleaning or a warranty check.

## Stack

- Swift 6 (language mode 6, strict concurrency) + SwiftUI, iOS 18+.
- All models, calculations, parsers and sync live in the local Swift package **PelagicKit**. App targets stay thin so iPad, Mac and Watch targets can reuse it.
- **SwiftData** for local, offline-first storage.
- **Supabase**: Postgres + PostGIS, Auth (Sign in with Apple + email), Storage for photos. Supabase is the shared backend for every platform: devices sync through it, **not iCloud**, so Android and the web can join later.
- **Swift Charts** for dive profiles, **MapKit** for maps, **StoreKit 2** for purchases.
- **Swift Package Manager only.** No CocoaPods, no Carthage.
- Tests use **Swift Testing** (`import Testing`, `@Test`, `#expect`).

## Platforms, in order

1. iPhone (v1)
2. iPad and Mac (same SwiftUI code, adapted layouts)
3. Apple Watch companion
4. Android (native app on the same Supabase backend) and a web app for PC

Never bury logic that Android or the web will also need inside a view or an Apple-only API. **The Supabase schema and the PelagicKit tests are the spec other platforms will follow.** Write tests so another team could port them.

## Free vs Pelagic Pro

(The tier is "<display name> Pro"; use `Brand.proName` in UI.)

- **Free:** log dives by hand and edit any field (including the dive title), dive count, file import and dive computer sync, a map pin per dive, export, friends, sharing dives to Instagram and with friends, trips, buddy dives and buddy sharing, the Gear Locker itself with kits and usage (Serge, 2026-12-15), and species (the species list, species pages and the life list; Serge, 2026-12-12).
- **Give more away free than rivals do** (Serge, 2026-12-15). Before gating anything new, check `docs/feature-plan.md` and the free tiers it lists for competing apps.
- **Pro (paid):** everything else: the full interactive profile chart and advanced stats, dive site registry pages, gear service schedules and reminders (`gearMaintenance`), photos, year in review, conditions, the tech diving section (trimix, doubles, stage and deco tanks, deco stops, tech equipment).
- Every Pro feature checks the one **`EntitlementsService`** (`PelagicKit/Sources/PelagicKit/Services/EntitlementsService.swift`) with `access(to: ProFeature)`. Never check StoreKit, a flag or a user default directly from a feature. Free features are never gated and must not be added to `ProFeature`.
- Debug builds can switch Pro on and off (`EntitlementsService.debugOverride`). Debug builds start as Pro. Only expose the switch in `#if DEBUG` UI.
- **If Pro lapses, nothing is deleted or hidden: Pro data becomes read-only** (`FeatureAccess.readOnly`). It stays visible and exportable.

## Rules for every session

- **Store everything in metric:** meters, bar, °C, liters, seconds, UTC timestamps. Convert only for display, per user setting (metric or imperial, bar or psi: `UnitPreferences`). Never store converted values. Conversions live in `Calculations/UnitConversion.swift`.
- **Offline first:** every write lands in the local store, then syncs. The app must work fully with no signal (dive boats). A missing backend config or no network must never block logging.
- **Every screen ships with an empty state, loading state, error state and dark mode.** Add a Preview for each, including a dark one.
- **Unit-test every calculation:** SAC and RMV, unit conversion, maintenance due dates, import parsing.
- **Keep views small. Logic lives in PelagicKit, not in views.**
- **Keep a set of realistic sample dives** so every screen works in Xcode Previews. (Not created yet; add them to PelagicKit with the first dive model.)
- **Never present invented real-world facts** (dive sites, species, service intervals) as true. Use clearly labelled placeholders, e.g. "Sample Reef (placeholder)".
- **Ask Serge before adding any third-party dependency.** This includes build tools such as XcodeGen or SwiftLint, not just packages.

## Release plan

- **v1:** manual logging, dive detail with profile chart, file import, site registry, gear locker, photos, basic species tags, friends, shared trips, share cards, free tier + Pelagic Pro.
- **v2:** Bluetooth sync from dive computers. Which brands and models can be downloaded directly (BLE via libdivecomputer) and which need a file export or partner API is recorded in **`docs/dive-computer-support.md`**. Work from it, and re-check its sources before relying on a row.
- **v3:** species catalog for more regions (started early: see `docs/species.md`), "who saw what" on each dive, ID help.
- **v4:** weather, tides and dive conditions.

Features added to match or beat competing apps (Serge, 2026-12-15): Stamps (our badges; never call them "badges" in the app), a stats section as deep as Slopes or Flighty, Home Screen widgets, a Lock Screen and Dynamic Island dive timer, Apple Health import (Apple Watch Ultra dives), paper logbook scanning, a dive "divability" score and dive planning. How and when each is built: **`docs/feature-plan.md`**. Divability, planning and no-stop limit rules (Bühlmann ZH-L16C, air and nitrox; Serge, 2026-12-25): `docs/divability-and-planning.md`.

## Repository layout

```
Pelagic.xcodeproj         iPhone app project (Xcode 16+ folder-synced groups)
App/                      App entry point and wiring (PelagicApp, AppEnvironment)
Features/                 One folder per feature; small SwiftUI views only
DesignSystem/             Brand, colors, typography, reusable components
Resources/                Assets.xcassets; SupabaseConfig.plist (gitignored)
Widgets/                  Widget extension: widgets and the dive timer's Live Activity
WidgetShared/             Compiled into both the app and the widget extension
PelagicTests/             App test target (wiring, not logic)
Config/                   xcconfigs (Brand = display name + bundle ID) and the Supabase example plist
PelagicKit/               Local Swift package: all non-view code
  Sources/PelagicKit/
    Models/               Domain types (SwiftData models go here)
    Services/             Entitlements, and later auth, photos, sharing
    Calculations/         Unit conversion, SAC/RMV, maintenance due dates
    Import/               File, dive computer and paper logbook parsers
    Sync/                 Supabase config and client, sync engine
  Tests/PelagicKitTests/  Package test target: the cross-platform spec
docs/                     Research and decision records (dive-computer-support.md)
```

The project uses **folder-synced groups**: any file you add under `App/`, `Features/`, `DesignSystem/`, `Resources/`, `Widgets/`, `WidgetShared/` or `PelagicTests/` is picked up by its target automatically. Do not hand-edit `project.pbxproj` to add files. Anything placed in `Resources/` is bundled into the app.

PelagicKit folders are organisation inside one module. Split into separate modules only if build times or boundaries call for it, and ask first.

## Configuration and secrets

- Supabase URL and key are read from `Resources/SupabaseConfig.plist`, which is **gitignored**. Copy `Config/SupabaseConfig.example.plist` there and fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY` (Supabase dashboard, Project Settings > API).
- Only the anon (publishable) key goes in the app. **Never the service role key.** Security comes from Row Level Security policies in Postgres.
- If the file is missing or still holds `REPLACE_ME`, the app runs offline (`AppEnvironment.Backend.unavailable`) rather than crashing.
- Bundle ID is set in `Config/Brand.xcconfig` (`PELAGIC_BUNDLE_ID`). To sign with another ID on the command line, override `PELAGIC_BUNDLE_ID`, never `PRODUCT_BUNDLE_IDENTIFIER`: the widget extension and the App Group are named from it.

## How to build and test

- App: open `Pelagic.xcodeproj` in Xcode 16 or later, scheme **Pelagic**, run on an iPhone simulator. `Cmd-U` runs both the app tests and the PelagicKit tests.
- Package only: `cd PelagicKit && swift test` (on a Mac; the package targets Apple platforms).
- Run the tests for what you changed before saying it works. If you could not build or test (e.g. no Xcode in your environment), say so plainly.

## Conventions

- Swift 6 strict concurrency: UI-facing services are `@MainActor @Observable`; value types and protocols crossing actors are `Sendable`.
- Inject services through `AppEnvironment` and the SwiftUI environment, not singletons.
- Write new calculations as pure functions or value types in PelagicKit with tests next to them in `PelagicKitTests`.
- Name Pro checks after the feature (`entitlements.access(to: .gearMaintenance)`), and handle `.readOnly` by disabling edits, never by hiding data.
- The Supabase schema lives in `supabase/migrations/` (one new file per change, never edit an applied one) with SQL checks in `supabase/tests/`. Synced tables share one shape (id, user_id, modified_at, deleted, payload, updated_at) and last write wins; see `docs/supabase-setup.md`. A new synced object needs a table in that shape, a `SyncTable` case and tests in `PelagicKitTests/Sync`.

## Open decisions

- **Supabase SDK.** `supabase-swift` 2.x was approved by Serge (2026-12-06) and is PelagicKit's only dependency. Only `Sync/SupabaseBackend.swift` and `Sync/SupabaseAuthProvider.swift` import it; everything else goes through `SyncRemote` and `AuthProvider` so tests run without a network.
- **Bundle ID** `com.example.pelagic` is a placeholder (guess).
- **App icon and accent color** are empty placeholders.
- **Dive computer download library.** libdivecomputer (LGPL-2.1) is the likely base for v2 Bluetooth sync, but it is a third-party dependency and has not been approved, and the LGPL plan for the App Store needs a legal check. See `docs/dive-computer-support.md`.
- **Weather and sea conditions** come from Open-Meteo (approved "for now", 2026-12-14). Its free API is non-commercial only: a paid launch needs its commercial plan. See `docs/conditions.md`.
- **Supported orientations:** portrait only on iPhone for now (guess; revisit for iPad).
