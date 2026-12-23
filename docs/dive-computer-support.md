# Dive computer support: what we can download directly, and what needs a private format or partner API

Status: research record, checked 2026-12-04. Re-check the sources before building against any row: device lists change every few months.

This is the working reference for **v2 (Bluetooth sync from dive computers)** and for the file importers in v1. It answers one question per brand: can Pelagic talk to the computer itself, or do we have to go through the vendor's format, cloud or partner program?

## The short version

| Route | What it means | Brands |
|---|---|---|
| **Direct over Bluetooth LE** | An open or reverse-engineered protocol exists in libdivecomputer. iPhone can download with no vendor permission. | Shearwater, Suunto (EON Steel / EON Core / D5 only), Scubapro (current BLE models), Mares (current models), Aqualung / Apeks / Oceanic / Sherwood (current BLE models), Cressi (current models), Heinrichs Weikamp OSTC, Ratio, Halcyon, Divesoft, Deep Six / Crest / Genesis / Scorpena, Deepblu, Oceans, McLean, Seac Tablet |
| **Direct, but cable only** | Supported by libdivecomputer over USB serial, USB HID or IrDA. Not reachable from an iPhone; possible later from the Mac app. | Older Suunto (D4i, D6i, Zoop/Vyper Novo, Vyper, Cobra...), older Scubapro/Uwatec (IrDA Galileo, Aladin), older Mares, older Oceanic / Aeris / Sherwood / Tusa, Cochran, Atomic Aquatics, Liquivision, Reefnet, DiveSystem iDive (1st gen) |
| **No direct protocol: file or partner API** | Nobody has an open download protocol. We get the data from an exported file (FIT) or the vendor's cloud API, which needs partner approval. | **Garmin Descent** (all models), **Suunto Ocean / Nautic / Nautic S**, Apple Watch Ultra (via HealthKit, which is open) |
| **Private file formats** (import side only) | The vendor's desktop/cloud database is undocumented. | Shearwater Cloud `.db`, Garmin Connect (cloud only), Suunto app (cloud only) |

Serge's Peregrine TX is in the first row: libdivecomputer lists `Shearwater, Peregrine TX` over BLE.

## iPhone constraint: BLE only

An iPhone app can only reach a dive computer over **Bluetooth Low Energy** (Core Bluetooth). It cannot use:

- **Bluetooth Classic (SPP/RFCOMM)**: needs Apple's MFi program and an MFi chip in the device. This rules out the Classic-only models: Shearwater Predator, Petrel 1, Nerd 1; Ratio iX3M GPS (pre-2021); Heinrichs Weikamp Frog; Tecdiving.
- **USB serial, USB HID or IrDA cradles**: iOS has no user-installable serial drivers. These become possible in the Mac app (platform step 2).

So "supported by libdivecomputer" is not enough for v2 on iPhone: the model must have `BLE` in libdivecomputer's transport list. The appendix lists every such model.

Android also has BLE (and Classic SPP without MFi), so the same protocol layer serves the Android app later. The web app is weaker: Web Bluetooth works only in Chromium browsers, not Safari.

## Brand by brand

"lib" = libdivecomputer upstream (`libdivecomputer/libdivecomputer`, master at commit `54d077e`, 2026-11-26). "SS fork" = Subsurface's fork (`subsurface/libdc`, branch `Subsurface-DS9`, 2026-11-23), which adds a few things upstream lacks.

| Brand | Direct BLE on iPhone | Cable only (Mac later) | No direct route | Official SDK / API for third parties |
|---|---|---|---|---|
| **Shearwater** | All current models: Peregrine, Peregrine TX, Perdix 2, Perdix 3, Perdix AI, Petrel 2, Petrel 3, Teric, Tern, Tern TX, Nerd 2 | Petrel 2 and Perdix also over serial | Predator, Petrel 1, Nerd 1 are Bluetooth Classic only | None public. Shearwater shared BLE details and the log record format with Subsurface by email (2017), not as a published spec. Shearwater Cloud's `.db` is undocumented. |
| **Suunto** | EON Steel, EON Steel Black, EON Core, D5 | D4i, D6i, D9tx, DX, Zoop Novo, Vyper Novo, Vyper Air, Cobra 3 and older (USB cable) | **Ocean, Nautic, Nautic S**: not in lib or SS fork. They use a new BLE protocol (Linus Torvalds on the Subsurface list, Aug 2024). Only route: FIT export from the Suunto app. | Suunto API (partner program, companies only, free, reviewed weekly). Delivers workouts as FIT via OAuth2. Its docs do not mention dive data; confirm before relying on it for the Ocean. |
| **Garmin** (Descent Mk1/Mk2/Mk3, G1, G2, X50i, T2 transmitter) | **None.** No open BLE download protocol; Subsurface says Bluetooth will not work. | SS fork reads `.fit` files from the watch's `Garmin/ACTIVITY` folder over USB mass storage / MTP (Mac later). Upstream lib does not. | Yes: FIT file (user exports from Garmin Connect, or copies from the watch) | Garmin Connect Developer Program (Activity API: FIT files, business only, approval required). New applications were paused from spring 2026; a report dated 2026-10-22 says it reopened and added a personal API key for a user's own data only. The Activity API docs do not mention dives. The **FIT SDK and format are public**, so parsing FIT ourselves is fine. |
| **Scubapro** | G2, G2 TEK, G2 Console, G2 HUD, G3, Luna 2.0, Luna 2.0 AI, Aladin A1, Aladin A2, Aladin Sport Matrix, Aladin H Matrix | Meridian, Mantis, Mantis 2, Chromis (serial); Aladin Square (USB HID); Galileo Sol/Luna/Terra/Trimix and Aladin 2G/Tec (IrDA) | None | None public (vendor app is LogTRAK). |
| **Mares** | Sirius, Sirius L, Quad 2, Quad Ci, Quad, Quad Air, Puck 4, Puck Lite, Puck Pro, Puck Pro +, Puck Pro EZ, Puck Pro Ultra, Puck Air 2, Genius, Smart, Smart Air, Smart Apnea | Icon HD, Matrix, Nemo Wide 2, Puck 2, Horizon, Darwin, M1, M2, Nemo, older Puck | None | None public (vendor app is Mares App). |
| **Aqualung / Apeks / Oceanic / Sherwood** (one manufacturer, Pelagic Pressure Systems; lib calls the newest protocol `pelagic_i330r`) | Aqualung i200C, i300C, i330R, i330R Console, i470TC, i550C, i750TC, i770R; Apeks DSX; Oceanic Pro Plus X, Pro Plus 4, Geo 4.0, Geo Air, Veo 4.0; Sherwood Sage, Wisdom 4, Beacon | Older Oceanic (Atom, VT3, VT4, OC1, Geo 2.0...), Aqualung i100/i200/i300/i450T/i550, Sherwood Amphos/Wisdom 2-3, Aeris, Hollis, Tusa, Beuchat (serial cable) | None for listed models | None public (vendor app is DiverLog+). |
| **Cressi** | Cartesio, Goa, Leonardo 2.0, Donatello, Michelangelo, Raffaello, Neon, Nepto | Leonardo (1st gen), Giotto, Newton, Drake, Archimede, Edy | Any newer model not in the list | None public. The earlier note that Cressi is "patchy" is out of date: the current Goa-family models are listed with BLE. Real-world reliability is untested by us. |
| **Heinrichs Weikamp** | OSTC 2, 2 TR, 3, cR, Plus, Sport, Nano, 4, 5 | OSTC 1 / Mk2 / 2N / 2C (serial) | Frog is Classic only | HW is reported to publish its download protocol (not checked in this pass); if so, the most open vendor here. |
| **Ratio** | iX3M 2, iX3M 2 GPS, iX3M 2021 GPS, iDive 2, ATOM | iX3M Pro, iDive, iDive Color, iX3M 2021 Pro | iX3M GPS (pre-2021) is Classic only | None public. |
| **Smaller BLE brands** | Halcyon Symbios HUD and Handset; Divesoft Freedom, Liberty; Deep Six Excursion, Crest CR-4, Genesis Centauri, Scorpena Alpha (one platform); Deepblu Cosmiq+; Oceans S1; McLean Extreme; Seac Tablet | Seac Action, Screen, Jack, Guru | | None public. |
| **Apple Watch Ultra** (Depth app, Oceanic+ and other watch dive apps) | Not a protocol: read from **HealthKit**. `HKQuantityTypeIdentifier.underwaterDepth` and `.waterTemperature` are public HealthKit types; reading needs only the user's HealthKit permission. | | | Recording dives in our own Watch app later needs Core Motion's `CMWaterSubmersionManager`: the Shallow Depth entitlement (6 m) is self-serve, full depth (40 m) needs an Apple entitlement request. |

## Licensing

- **libdivecomputer is LGPL-2.1** (checked `COPYING` in both upstream and the Subsurface fork).
- LGPL lets a closed-source app use the library, but the app must let users replace the library with a modified version (LGPL 2.1 section 6). iOS code signing makes that awkward. The usual approach on the App Store: ship libdivecomputer as a **separate dynamic framework** (not statically linked into our binary), publish its source and any changes we make, credit it in the app, and be ready to supply what someone needs to relink. Subsurface-mobile ships on the App Store with libdivecomputer, but Subsurface is itself open source, so it does not prove the closed-app case. **Get a legal opinion before shipping v2.**
- **Porting libdivecomputer's C code to Swift counts as a derivative work**, so the port would also be LGPL. A clean-room implementation from vendor docs avoids that, but among the major brands only Heinrichs Weikamp is reported to publish its protocol.
- Using libdivecomputer is a **third-party dependency**, so per CLAUDE.md it needs Serge's approval first. A Swift wrapper exists, `deepsealabs/libdc-swift` (LGPL-2.1, iOS 15+, Core Bluetooth). It is small (about 16 stars) and also not approved; evaluate it against wrapping libdivecomputer ourselves.
- Garmin FIT SDK: public, free to use under Garmin's FIT license. Vendor cloud APIs (Garmin, Suunto) come with their own agreements, which limit how the data may be used and can add fees (Garmin's agreement allows future fees on 30 days' notice).

## What this means for Pelagic

1. **v1, file import (no permission needed):** UDDF, Subsurface XML, CSV, MacDive export, and **FIT**. FIT covers Garmin Descent and Suunto Ocean/Nautic, the two big brands with no direct route. All parsers live in `PelagicKit/Import/` with tests.
2. **v2, Bluetooth download:** our own code (see below), not libdivecomputer. Start with Shearwater, since Serge can test it on his Peregrine TX, then Suunto EON/D5, Scubapro, Mares, Aqualung/Oceanic, Cressi. Store the raw dive bytes and the computer's fingerprint per dive so a re-download only fetches new dives and we can re-parse later.
3. **Apple Watch:** read dives from HealthKit; no partner program needed.
4. **Partner programs (optional, later):** Garmin Connect Developer Program for automatic Garmin sync, Suunto partner program for the Ocean. Both need a company applicant and approval, and neither documents dive data, so they are not on the v1 or v2 critical path.
5. **Shearwater Cloud `.db`:** undocumented. Prefer Bluetooth download or Shearwater Cloud's own exports over parsing the database.

### What is built (2026-12-23)

**Decision (Serge, 2026-12-23): we write our own protocol code, Shearwater first, and do not use libdivecomputer.** It is LGPL, so never copy or port from it, and don't read its source while writing ours.

- **Source for Shearwater:** the [Dive Computer Protocols specification](https://github.com/michidk/divecomputer-rs) (MIT or Apache-2.0, commit `867ad00`), a written description, not code. It uses libdivecomputer as a factual reference and states that it copies nothing from it. It covers about 40 protocol families, so it is the place to start for the next brand. Record any future source here the same way.
- **Provenance note:** before the decision, while weighing the library, the Claude session that later wrote this code had read libdivecomputer's Shearwater download files (`shearwater_common.c`, `shearwater_petrel.c`), not its dive parser. The code was then written from the specification with that copy deleted, and nothing was copied. If a strict clean-room record is ever needed, mention this to the lawyer.
- `DiveComputers/Shearwater/`: framing, decompression, the download and the log reader, tested against the specification's worked examples and a pretend computer. Models: every Shearwater with Bluetooth LE except the Perdix 3.
- `App/BluetoothDiveComputers.swift`: the Core Bluetooth side. It only carries packets.
- `DiveComputerConnector`: what a platform supplies (find computers, download newer dives).
- `DownloadedDive` and `DownloadedDiveConversion`: a dive as the computer sent it, and the rules that turn it into a `DiveLog`.
- `DiveComputerDownload`: the steps (search, download, review, save). A computer's newest dive is remembered only after a complete download is saved, because computers send the newest dive first.
- `KnownDiveComputers`: computers this phone has used, and where the last download stopped.
- The untouched bytes of every downloaded dive are kept on the phone in Application Support/DiveComputerData, so a dive can be read again after a fix.

**Not yet confirmed on a real computer.** The specification marks these as unsure: how lists longer than 48 dives continue, whether the first sample is at 0 or 10 seconds (we use 10), and below-zero temperatures. Computers whose firmware still writes the older log format are told to update.

**Shearwater's own route.** Shearwater's [Partner Integration Program](https://shearwater.com/pages/partner-integration-program) (checked 2026-12-23) says it is not planning new direct Bluetooth integrations on the Perdix 3 and will offer an account connection (OAuth) to approved apps instead. Developers apply with a form. That is the likely way to support the Perdix 3 and later models.

Free vs Pro: dive computer sync and file import are free features (CLAUDE.md), so none of this goes behind `ProFeature`.

## Sources

- libdivecomputer device table: `src/descriptor.c` in https://github.com/libdivecomputer/libdivecomputer (master `54d077e`, 2026-11-26) and https://github.com/subsurface/libdc (`Subsurface-DS9`, 2026-11-23)
- Garmin over Bluetooth not supported, USB / FIT only: https://groups.google.com/g/subsurface-divelog/c/3mSUNKWmqo4 (May 2024)
- Suunto Ocean uses a new BLE protocol, FIT import works: https://groups.google.com/g/subsurface-divelog/c/5640mbRaxQE (Aug 2024)
- Shearwater shared BLE and log format details informally: https://mid.mail-archive.com/subsurface@subsurface-divelog.org/msg12489.html (Apr 2017)
- Garmin Activity API: https://developer.garmin.com/gc-developer-program/activity-api/
- Garmin program pause: https://tryterra.co/blog/garmin-connect-developer-program-pause ; reopening and personal API: https://the5krunner.com/2026/10/22/garmin-personal-api/ (third-party reports, not confirmed on Garmin's site)
- Suunto API: https://apizone.suunto.com/
- HealthKit diving types: https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier
- Apple Watch submersion data and entitlements: https://developer.apple.com/documentation/coremotion/accessing-submersion-data
- Swift wrapper: https://github.com/deepsealabs/libdc-swift

## Appendix: every model libdivecomputer can download over BLE (upstream, 2026-11-26)

These are the models an iPhone build could support with libdivecomputer. Names are as libdivecomputer spells them.

| Brand | Models |
|---|---|
| Apeks | DSX |
| Aqualung | i200C, i300C, i330R, i330R Console, i470TC, i550C, i750TC, i770R |
| Cressi | Cartesio, Donatello, Goa, Leonardo 2.0, Michelangelo, Neon, Nepto, Raffaello |
| Crest | CR-4 |
| Deep Six | Excursion |
| Deepblu | Cosmiq+ |
| Divesoft | Freedom, Liberty |
| Genesis | Centauri |
| Halcyon | Symbios HUD, Symbios Handset |
| Heinrichs Weikamp | OSTC 2, OSTC 2 TR, OSTC 3, OSTC 4, OSTC 5, OSTC cR, OSTC Nano, OSTC Plus, OSTC Sport |
| Mares | Genius, Puck 4, Puck Air 2, Puck Lite, Puck Pro, Puck Pro +, Puck Pro EZ, Puck Pro Ultra, Quad, Quad 2, Quad Air, Quad Ci, Sirius, Sirius L, Smart, Smart Air, Smart Apnea |
| McLean | Extreme |
| Oceanic | Geo 4.0, Geo Air, Pro Plus 4, Pro Plus X, Veo 4.0 |
| Oceans | S1 |
| Ratio | ATOM; iDive 2 (Free, Fancy, Easy, Pro, Deep, Tech, Reb); iX3M 2 (Gauge, Easy, Pro, Deep, Tech+); iX3M 2 GPS (Gauge, Easy, Pro, Deep, Tech, Reb); iX3M 2021 GPS (Fancy, Easy, Pro, Deep, Tech+, Reb) |
| Scorpena | Alpha |
| Scubapro | Aladin A1, Aladin A2, Aladin H Matrix, Aladin Sport Matrix, G2, G2 Console, G2 HUD, G2 TEK, G3, Luna 2.0, Luna 2.0 AI |
| Seac | Tablet |
| Shearwater | Nerd 2, Perdix, Perdix 2, Perdix 3, Perdix AI, Peregrine, Peregrine TX, Petrel 2, Petrel 3, Teric, Tern, Tern TX |
| Sherwood | Beacon, Sage, Wisdom 4 |
| Suunto | D5, EON Core, EON Steel, EON Steel Black |

Brands with no BLE model in libdivecomputer (cable only): Aeris, Atomic Aquatics, Beuchat, Citizen, Cochran, Dive Rite, DiveSystem, Hollis, Liquivision, Reefnet, Seemann, Sporasub, Subgear, Tecdiving, Tusa, Uwatec, Zeagle.
