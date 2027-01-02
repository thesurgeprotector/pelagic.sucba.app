# Automatic dive details

Decision record (Serge, 2026-12-14). Every detail below has its own switch
in Settings > Automatic Details (`LogAutomationSettings`, stored on the
device under `log.automation`). All start on. Switching one off only stops
the app filling or showing it; nothing the diver typed is deleted.

| Switch | What it does | Where the rule lives |
| --- | --- | --- |
| Dive numbers | Numbers dives in date order from the first dive number. Off: only typed numbers show. | `DiveNumbering.numbers(automatic:)` |
| Surface interval | Time since the previous dive's exit; a typed interval always wins. Over 36 h it reads as whole days since the last dive. Off: only typed ones. | `SurfaceInterval.seconds(automatic:)` |
| Gas used and SAC | Gas breathed (pressure used × tank water capacity), SAC and RMV. | `GasConsumption` |
| Night and early morning tags | Tags the dive Night or Early Morning (`dawn`) from sunrise and sunset at its pin or site. | `SunTimes`, `DaylightPeriod`, `SunTags` |
| Moon phase | Phase and lit fraction at the dive's start. | `MoonPhase` |
| Tide stage | High, low, rising or falling, from the conditions lookup's sea levels. | `TideStage` |
| Likely species | Top 10 species likely (then possible, never unlikely) at the place this month; tapping one adds it and the next moves up. Any species already on the dive, however it was added (tick, group list, typed name), is left out of this list and of each group's top 5, on that dive only (Serge, 2026-12-30). | `LikelySpecies` |

Dive site auto-match (nearest site from the pin) is left for later, when the
site catalog is bigger (Serge, 2026-12-14).

## Rules worth knowing

- **Sun times** are worked out on the device (NOAA solar equations, about a
  minute between the polar circles) for the solar day at the place, so they
  don't depend on the dive's time zone being right.
- **Night** is an entry after sunset, up to 3 h before sunrise (or polar
  night); **early morning** (`dawn`) from 3 h before sunrise until sunrise;
  else **day** (Serge, 2026-12-14). `dusk` stays a dive type the diver can
  tick but is not tagged automatically.
- **Time zones** (`DiveTimeZone`, `PlaceTimeZoneService`): every dive with a
  pin or site is moved into its place's zone, found with Apple's geocoder
  and remembered per 0.1° square (open sea: whole hours from the longitude).
  A dive saved with another zone (the phone's when logged at home, or "UTC"
  clock time from a file) keeps the clock time the diver saw; a dive with no
  zone (file time with its own offset) keeps its moment. This runs at launch
  and after saves; conditions lookups wait for it so they use the right hour.
- **Tags** are added when a new dive is saved or imported. On an edit they
  change only when the dive moves to another period (new time or place), so
  a tag the diver removed stays removed. `dawn` and `dusk` are new
  `DiveType` values.
- **Moon** uses Meeus' low-precision formulas; the lit fraction is good to
  well under 1 %. Same everywhere on Earth, so no place is needed.
- **Tide stage** needs the sea lookup (Open-Meteo, from about 2022): the sea
  request now covers the day before and after the dive so highs and lows
  around it are in the answer. Highs and lows are the peaks of the hourly
  sea level, timed by a parabola fit; within 1 h of one the stage is that
  turn. It is a model, not a tide table, and roughest close to shore; the
  dive page says so. Readings saved before this (`lookupVersion` nil) are
  looked up again once. When a dive has no tide the dive page says why: not
  looked up yet, before 2022, or no data at that spot.
- **Likely species** reuse `SpeciesSiteList` and `Likelihood` for every
  group, keep Likely and Possible, sort Likely first, and leave out species
  already on the dive.

## Free and Pro

Numbers, surface interval, gas/SAC, the tags and likely species are free.
Sunrise, sunset and moon on the dive page are part of conditions (Pro); a
tide stage already looked up stays visible after Pro lapses.
