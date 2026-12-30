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
- Synced through `dive_plans` (migration `20261224100000`). Until the live
  database has it, dives keep syncing and plans wait on the device.
- Backups include plans.

## No-stop limits and dive time

Asked for by Serge 2026-12-25; he chose the Bühlmann model. Code:
`Calculations/NoStopModel.swift` and `Models/DiveSchedule.swift`. Their header
comments are the rules; the tests are the spec.

**Model.** Bühlmann ZH-L16C (16 tissues, nitrogen only) with gradient factors.
Air and nitrox, sea level, no-stop dives only. No decompression stops, helium,
altitude or oxygen exposure over a day (CNS, OTU).

**Source and licence.** A. A. Bühlmann, *Decompression – Decompression Sickness*
(1984) and *Tauchmedizin*; gradient factors from Erik Baker. The constants were
read on 2026-12-25 from the table on
[Wikipedia](https://en.wikipedia.org/wiki/B%C3%BChlmann_decompression_algorithm);
the book itself was not checked. The formulas and constants are published science,
and copyright doesn't cover facts, systems or methods
([US Copyright Office](https://www.copyright.gov/help/faq/faq-protect.html)). The
code is our own: nothing was copied from Subsurface, dipplanner or any other
planner, and no agency table (PADI and others) is reproduced. This is our reading,
not legal advice.

**Checks** (2026-12-25), minutes on air:

| Depth | Ours, medium | [dive-tables.com](https://dive-tables.com/ndl-calculator-en) at 85% |
| --- | --- | --- |
| 18 m | 43 | 43 |
| 20 m | 32 | 32 |
| 25 m | 18 | 18 |
| 30 m | 12 | 12 |
| 40 m | 6 | 6 |

[DiveCalc](https://www.divecalc.app/tools/bottom-time) also gives 12 min at 30 m
with 40/85. Medium is never longer than the US Navy's revision 7 no-stop limits
from 40 to 130 ft. Repeat dives were checked against a separate second-by-second
calculation, not against another planner.

**Caution setting**, per plan: the three recreational settings of Shearwater's
computers, 45/95, 40/85 (our default) and 35/75. Only the second number matters
without decompression stops.

**Dive time from max and average depth.** The first third of the dive counts at the
max depth and the rest at the depth that gives the average. The shape is our own
assumption, so the card says what it counted and also shows the limit at the max
depth. Dive time left empty = the shorter of 90% of the no-stop limit and the time
the gas lasts before the reserve. A typed time is kept and checked.

**Several dives.** The first dive stays in the plan's own fields, so older saved
plans still open; later ones are in `moreDives`. Each carries the nitrogen of the
dives before it, including dives in the log and other plans in the 48 hours before.
Dives that can't be counted (no depth or time, helium) are reported on the card.
A plan edited by an app build from before 2026-12-25 loses its later dives.

**Max time chart.** Every meter from 9 to 40 m, or every 5 ft from 30 to 130 ft,
for the dive's gas, stopping at its ppO2 1.4 depth.

**Past the gas's depth** (Serge, 2026-12-25). A dive planned deeper than its mix
allows at a ppO2 of 1.4 says "Exceeds the safe depth for EAN36" in red, with the
limit: above the dive's figures, under the max depth field, by the gas picker, in
the gas plan and as a red line in the max time chart. No dive time or no-stop
limit is shown, because either would read as allowed.
