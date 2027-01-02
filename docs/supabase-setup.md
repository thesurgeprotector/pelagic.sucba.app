# Supabase setup

How to connect the app to a Supabase project. About 15 minutes, once.

## 1. Create the project

1. Sign in at supabase.com and create a new project. Pick the region closest to most divers (you can't move it later). Save the database password somewhere safe.
2. In **Project Settings > API**, copy the **Project URL** and the **anon / publishable key**. Never use the service role key in the app.

## 2. Create the tables

Either:

- **SQL editor:** open **SQL Editor**, then paste and run every file in `supabase/migrations/` in name order (they can go in one run). Don't skip `20261211000000_api_grants.sql`: new Supabase projects don't let the app's roles use tables until they are granted.
- **Supabase CLI:** `supabase link --project-ref <ref>` then `supabase db push`.

To check the rules, paste `supabase/tests/sync_rules_test.sql` into the SQL editor and run it. Every line should say `ok:`; it rolls itself back, so it leaves nothing behind.

## 3. Turn on sign-in

**Email:** on by default (**Authentication > Sign In / Providers > Email**). With "Confirm email" on, new accounts get a link to tap before they can sign in; the app tells them so.

**Sign in with Apple** (needs a paid Apple Developer account):

1. In Xcode, set your paid team on the Pelagic and widget targets, and change the bundle ID in `Config/Brand.xcconfig` from the placeholder. The **Sign in with Apple** capability is already in `Config/App.entitlements`; automatic signing registers it. A free team can't sign it.
2. In Supabase, **Authentication > Sign In / Providers > Apple**: turn it on and add the app's bundle ID under **Client IDs**. The native iPhone flow needs nothing else (no secret key, no redirect URL).

## 4. Give the app the keys

Copy `Config/SupabaseConfig.example.plist` to `Resources/SupabaseConfig.plist` (it is gitignored) and fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY`. Without this file the app runs offline and the Profile tab says sync isn't set up.

## How sync works

- Every write lands in the local SwiftData store first. Sync runs after edits (2 seconds later), when the app opens, and on "Sync now" in Profile > Account & Sync. No signal just means "Offline, changes will sync later".
- Each synced table (`profiles`, `logbook_settings`, `gear_items`, `diver_sites`, `dives`) has the same columns: `id`, `user_id`, `modified_at` (device clock), `deleted` (tombstone), `payload` (the object as JSON), `updated_at` (server clock). Clients only write the first four plus payload; triggers copy query columns (start time, PostGIS location, depth, gear kind) out of the payload.
- Last write wins on `modified_at`, enforced by the `sync_guard` trigger, so a phone that was offline for a week can't overwrite newer edits. Clients pull rows with `updated_at` after their last cursor (minus 10 seconds of overlap).
- Photos go to the private `dive-photos` bucket as `<user id>/<photo id>` and `<user id>/<photo id>-thumb.jpg`; the profile photo to `avatars/<user id>/avatar.jpg`. Storage policies only allow a user's own folder.
- Signing out keeps every dive on the device. Signing in with a different account uploads what's on the device to that account.

Android and the web follow the same rules: `PelagicKitTests/Sync` and `supabase/tests` are the spec.

## Not done yet

- Photo files removed from a dive stay in storage (no clean-up job yet).
- Video clips stay in the Photos library; only their poster frame syncs.
- Friends and shared trips from the app come with their own features.
- Adding a reviewer is done in the SQL editor: see "Divers' sites and public submissions" in `docs/dive-sites.md`.
