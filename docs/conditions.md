# Dive weather and sea conditions

Decision record (Serge, 2026-12-14).

## What it does (Pro)

When a dive is saved, the app looks up the weather and sea at the dive's pin
(or its registry site's pin) for the hour in the middle of the dive, and:

- stores the raw readings in `DiveEnvironment.measured` (metric: °C, m, s, m/s);
- fills the diver-facing fields (surface temp, air temp, current, waves,
  weather) only when they are empty, and marks them in `autoFilled`;
- never overwrites a value the diver typed. Changing an auto-filled field by
  hand drops its mark (`ConditionsAutofill.reconciled`, run on every save).

Settings > Weather and Sea Conditions has the on/off switch (on by default)
and "Fill Conditions for Past Dives" for the existing logbook. Lookups need a
connection; a dive saved offline is filled on its next save or the next run.
Freshwater dives skip the sea lookup (it would return the nearest sea).
"Copy last dive" copies the diver's own conditions, not the looked-up ones.
The sea lookup covers the day before and after, for the tide stage (see
`docs/log-automation.md`).

The rules live in `PelagicKit/Calculations/ConditionsAutofill.swift` and are
pinned by `PelagicKitTests/Conditions`; other platforms follow those tests.
The diver-field bands (wave height, current speed) are the app's own choice,
not an official scale.

## Source: Open-Meteo

Approved by Serge "for now" (2026-12-14) after comparing Stormglass, World
Weather Online, Xweather, Apple WeatherKit and Copernicus/NOAA directly.
Everything goes through the `ConditionsProvider` protocol, so the source can
change without touching the app.

- Air: archive API (ERA5 etc., 1940 on); the forecast API for the last 60 days.
- Sea, best model: waves, swell, sea temperature, current, sea level from ~2022.
- Sea, older dives: waves only, from ERA5-Ocean (`models=era5_ocean`).
- Checked against the live API on 2026-12-14 (Palau, 2005/2019/2023/2026).
- Licence: data CC BY 4.0, credit "Weather data by Open-Meteo.com" wherever
  it is shown. The free API is **non-commercial only**: before a paid launch,
  buy the Standard plan (about $29/month) and pass its key
  (`OpenMeteoProvider(apiKey:)`), ideally via a Supabase function so the key
  stays off devices.
- These are model estimates on a 5 to 25 km grid, not observations; currents
  and tides near shore are the roughest. The dive page says so.

The forecast ahead uses the same source: see `docs/divability-and-planning.md`.

## If we leave Open-Meteo

The cheap path is an on-demand lookup: a small worker that reads one point
from Copernicus Marine (free, commercial use allowed with credit) and ERA5,
and caches the result on the dive (about 1 KB a dive). Mirroring the data
ourselves would be terabytes and is not worth it for a dive log.
