# Widgets, dive timer and Apple Health import

Built 2026-12-24 (feature-plan.md sections 3 and 4). All free.

## Apple Health import

`App/HealthDiveReader` only fetches; `PelagicKit/Import/HealthDiveMapper`
decides what a dive is. The rules are in its header and its tests are the spec.
In short: readings at 1 m or deeper make a dive, a surface break over 10 minutes
starts another, readings during a swim or other sport are left out, and short or
shallow runs outside a dive workout are offered unticked as possible snorkels.
The 4 m and 5 minute lines for that last rule are the app's own choice.

- Health never says whether reading was allowed, only that nothing was found, so
  the empty screen explains how to turn access on.
- Imported dives have source format `appleHealth` and keep an id, so a second
  import skips them. A dive also logged from a dive computer is skipped when it
  starts within 2 minutes and 1 m of the other (`ImportDeduplication`).
- Nothing is written to Health. Debug builds can add two made-up dives to the
  simulator's Health from the import screen.
- No dive starts ticked, and only ticked dives are imported (`ImportSelection`).
  Every likely dive used to start ticked, so tapping the one dive you wanted
  unticked it and imported the rest. Select All leaves out possible snorkels.
- Tried with real Apple Watch dives on 2026-12-24: the import reads them.

## Widgets

The app writes `WidgetSnapshot` to the shared App Group container whenever dives,
gear or display settings change (`App/WidgetUpdates`). Widgets only read that
file. What depends on today is worked out when drawing, and widgets redraw at
each midnight and when the next planned dive changes.

- Next Dive, Last Dive, Dive Count, Days Since Last Dive, Gear Due.
- Gear reminders are Pro, so without Pro the snapshot has no gear and Gear Due
  says so.
- The extension links PelagicKit, so it carries its own copy of the bundled lists
  (about 5 MB). Splitting PelagicKit would avoid that; ask Serge first.
- Next Dive shows the first planned dive that isn't over, and opens its plan. The
  rules are in `WidgetSnapshot+Plans`. A dive planned past its gas's depth says
  so and shows no dive time. Plans stay readable without Pro, so the widget is
  free; making a plan is Pro.

- Dives never live in the shared container. `DiveStore.liveConfiguration` pins the
  store to the app's own folder, because SwiftData otherwise moves it into the App
  Group as soon as the app has one (seen 2026-12-24).

## Dive timer

`DiveTimer` (rules) and `DiveTimerStore` (saving) are in PelagicKit;
`App/DiveTimerActivity` puts it on the Lock Screen. Buttons there and in
Shortcuts are App Intents that run in the app.

- Dive time, then surface interval. Ending a dive keeps it under "Ready to log";
  the app offers it the next time it opens. Nothing enters the log by itself.
- iOS takes a Live Activity off after 8 to 12 hours. The timer runs on in the app.
- App Shortcuts fail in unsigned simulator builds ("Unable to run App Shortcut");
  signed with a team they work.
- For someone on the surface. It is never dive guidance.

## Signing for a real iPhone

Checked on 2026-12-24 with a free Apple account (Xcode's Personal Team):

- The app, the widget extension, Health and the App Group all sign and install.
- `xcodebuild -allowProvisioningUpdates` registers the app IDs and Health, but
  left the App Group list in the profiles empty. The group had to be ticked once
  in Xcode, under Signing & Capabilities, for both the app and the widget
  target. Xcode then adds the literal group name to both entitlements files:
  undo that, because `group.$(PELAGIC_BUNDLE_ID)` already covers it.
- Name the iPhone in the build destination. Building for any iPhone failed with
  "Your team has no devices".
- Free profiles last 7 days. Reinstall over the app and never delete it, because
  the dives are stored inside it.
