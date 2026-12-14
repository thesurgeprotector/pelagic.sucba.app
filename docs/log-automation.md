# Automatic dive details

Decision record (Serge, 2026-12-14). Every detail below has its own switch
in Settings > Automatic Details (`LogAutomationSettings`, stored on the
device under `log.automation`). All start on. Switching one off only stops
the app filling or showing it; nothing the diver typed is deleted.

| Switch | What it does | Where the rule lives |
| --- | --- | --- |
| Dive numbers | Numbers dives in date order from the first dive number. Off: only typed numbers show. | `DiveNumbering.numbers(automatic:)` |
| Surface interval | Time since the previous dive's exit; a typed interval always wins. Off: only typed ones. | `SurfaceInterval.seconds(automatic:)` |
| Gas used and SAC | Gas breathed (pressure used × tank water capacity), SAC and RMV. | `GasConsumption` |
| Night, dawn and dusk tags | Tags the dive Night, Dawn or Dusk from sunrise and sunset at its pin or site. | `SunTimes`, `DaylightPeriod`, `SunTags` |
| Moon phase | Phase and lit fraction at the dive's start. | `MoonPhase` |
| Tide stage | High, low, rising or falling, from the conditions lookup's sea levels. | `TideStage` |
| Likely species | Tick-off list of species likely or possible at the place this month. | `LikelySpecies` |

Dive site auto-match (nearest site from the pin) is left for later, when the
site catalog is bigger (Serge, 2026-12-14).

## Rules worth knowing

- **Sun times** are worked out on the device (NOAA solar equations, about a
  minute between the polar circles) for the solar day at the place, so they
  don't depend on the dive's time zone being right.
- **Dawn** is an entry from 1 h before to 1 h after sunrise, **dusk** the
  hour before sunset, **night** after sunset or over 1 h before sunrise (or
  polar night). These are the app's own rule, not an agency definition.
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
  looked up again once.
- **Likely species** reuse `SpeciesSiteList` and `Likelihood` for every
  group, keep Likely and Possible, and sort Likely first. Unticking removes a
  sighting only if the diver added nothing to it (count, note, review).

## Free and Pro

Numbers, surface interval, gas/SAC, the tags and likely species are free.
Sunrise, sunset and moon on the dive page are part of conditions (Pro); a
tide stage already looked up stays visible after Pro lapses.
