# Divability score and dive planning

Built 2026-12-24 (feature plan sections 6 and 7). Other platforms follow the
tests in `PelagicKitTests/Planning`.

## Free and Pro

Proposed by Claude, **not confirmed by Serge yet**:

| | Free | Pro |
| --- | --- | --- |
| Divability | today's score, reasons, tide and warnings on a site page | the days ahead (`conditions`) |
| Planning | read existing plans, log a dive from one | make and change plans (`divePlanning`) |

## The score

0 to 100 for each hour, in `Calculations/Divability.swift`. **The app's own
guide, not an official scale and not safety advice**; every place that shows a
score says so. No published limits for recreational diving were found, so the
bands below are ours and easy to change in one place.

- Points off (straight lines between the points):
  - Waves: 0.5 m 0, 1 m 20, 1.5 m 40, 2 m 60, 3 m 95.
  - Surge at 10 m, from swell height and period (deep-water wave theory):
    0.1 m/s 0, 0.2 15, 0.4 45, 0.6 70, 0.8 90.
  - Wind, or gusts ÷ 1.4 if higher: 5 m/s 0, 8 15, 10.8 40, 13.9 70, 17.2 95.
  - Current: 0.25 m/s 0, 0.5 20, 1 60, 1.5 90.
  - Weather: thunder 90, fog 30, heavy rain or snow 25, lighter 5 to 10.
  - Rain in the last 24 hours (murky runoff): 5 mm 0, 20 10, 50 25.
- Score = 100 − the worst factor − a quarter of the others.
- An official warning caps it at 15, an advisory at 50.
- No wind reading means no score; no wave reading means none in the sea.
  Fresh water and cenotes skip the sea.
- A day's score is its best three daylight hours in a row.
- Visibility isn't forecast by anyone we use; recent rain is the only hint.

## Sources

- **Open-Meteo** forecast and marine APIs, 8 days, already used for logged dives.
  Free tier is non-commercial: see `docs/conditions.md`. Its documentation says
  tides and currents are not suitable for coastal navigation; the app calls tide
  times estimates.
- **US National Weather Service** alerts (api.weather.gov): open data, no key.
  Covers the US and its territories. Elsewhere the app says warnings aren't
  covered; if a check fails it says so. Shown: wind, sea, surf, storm,
  coastal flood and fog alerts; coastal flood statements and advisories never cap
  the score. It never shows that as "no warnings".
- A forecast is reused for 30 minutes and saved for 3 days, for boats with no signal.

## Plans

- A `DivePlan` is separate from logged dives, so it never counts in numbers,
  stats or stamps. "Log This Dive" opens a draft with the place, time, gear,
  gas, buddies and notes; depth, dive time and end pressure stay empty.
- A new plan starts tomorrow at 9:00 at the place (rough zone from the longitude
  when it is far from the phone's).
- The plan moves into the place's time zone when a forecast gives it, keeping
  the clock time.
- Gas plan (`Calculations/GasPlan.swift`): gas at the average depth, or the max
  depth without one; breathing rate typed, or the middle of the last ten dives
  (needs three). Reserve: two divers from the deepest point, twice the usual
  rate, 1 minute at depth, 9 m/min up, 3 minutes at 5 m, never under 50 bar.
  **No no-stop or decompression times**: those come from the dive computer.
- Synced through `dive_plans` (migration `20261224100000`). Until the live
  database has it, dives keep syncing and plans wait on the device.
- Backups include plans.
