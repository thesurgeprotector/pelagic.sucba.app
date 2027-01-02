# Species list

Decision record for the species list, species pages and life list (December 2026). Species are **free for everyone** (Serge, 2026-12-12), so nothing here checks `EntitlementsService`.

## What the diver sees

- On a dive, the Species card shows one chip per group (Sharks, Rays, Fish, Sea Turtles…). Groups with reports at the dive's place come first.
- Picking a group opens the **top 5** species reported at the dive's place in the dive's month (`SpeciesSiteList`). Each row shows "Likely", "Possible" or "Unlikely" and the report count; the info button opens the species page.
- Typing a name searches the bundled list (common, other and Latin names). A name that isn't there can be added **by hand**, with "Submit species for public record" (on by default). Those sightings go to the review queue below.
- The species page has up to 3 credited photos of live animals, common and Latin names with authority, group / order / family, IUCN status, a short description, a range map in three shades (red common, light orange reported, light yellow rare), and a month chart of reports near the place with only the current month's letter highlighted.
- Profile > Life List lists every species logged, grouped, newest first sighting first.

## Rules (Serge, 2026-12-12)

- Fallback for the top 5, "thin" meaning under 10 reports for the month in that group: 1 confirmed (research-grade) sightings → 2 plus unconfirmed sightings and the diver's own logs → 3 plus survey records → 4 the whole year.
- Likelihood (Serge, 2026-12-13), using the strongest range shade within 10 km (ranges stop at the coast) and this month's reports of any kind (confirmed, unconfirmed, survey, the diver's own logs; "official" = confirmed or survey): **Likely** = Reported or Commonly reported range with 3+ reports or 1 official one. **Possible** = Reported or Commonly reported range otherwise, or the Rarely reported edge with at least 1 report. **Unlikely** = outside the range, or the Rarely reported edge with no reports this month. The list is always ordered Likely, then Possible, then Unlikely (Serge, 2026-12-15), most reports first within each.
- Never show a dead or caught animal. No live photo = no photo, flagged in `needsPhoto` for a later hand check.
- Maps never cut off land. No seasonal colours on maps.

## Data and licences

Only CC0, CC BY, CC BY-SA and public domain. Non-commercial (NC) licences are excluded because the app has a paid tier (FishBase, AquaMaps and IUCN range maps are NC, so not used).

| What | Source | Licence |
|---|---|---|
| Names, authority, order, family | WoRMS | CC BY 4.0 |
| Sightings by month near a place | iNaturalist (research grade = confirmed) | data CC0/CC BY per record |
| Photos | iNaturalist, filtered to Alive and CC0/BY/BY-SA, picked by hand | per photo, credited |
| Survey records, range shapes | OBIS (iNaturalist's copy excluded so nothing counts twice) | CC0 / CC BY datasets |
| IUCN status | Wikidata P141 | CC0 |
| Description | Wikipedia summary | CC BY-SA |
| Coast for clipping ranges | Natural Earth 10 m | public domain |

## How it's built

- `scripts/species/source.json` holds the hand-checked pull (areas, monthly counts, curated photos). The pull runs in a browser because the build containers can't reach these APIs.
- `scripts/species/make-species.py` (numpy, scipy, scikit-image, shapely; build-time only, not app dependencies) turns OBIS grid cells into smoothed, land-clipped range polygons and writes `PelagicKit/Sources/PelagicKit/Resources/Species.json` (categories and areas) plus one `Species-<category>.json` per category, split again into `-1`, `-2`… past 40 MB, because GitHub refuses files over 100 MB. `Species.json` lists the parts in load order (`parts`). `make-species.py --split` re-splits an old single-file `Species.json`.
- Species ids are `worms:<AphiaID>`. A sighting picked from the list stores `speciesID`; a hand-entered one has none.
- First pull: 14 species (10 sharks, 4 sea turtles) and one area, Catalina Island, CA (20 km around 33.39, -118.42).
- 2026-12-13 (Serge: turtles at every dive site in their range): all 7 sea turtles. `pull-site-reports.js` (run in a browser) pulls turtle reports by month within 20 km of every registry dive site into `site-reports/turtles.json`; `make-species.py` turns each site with reports into an area whose id is the site's id (a dive at that site uses it). Where a place has fewer than 5 reported species, the list is topped up with species whose range covers it ("In its range, no reports here yet"); a pinned dive with no reports nearby gets the in-range list alone.
- Sharks follow the same way next.

## Review queue

`supabase/migrations/20261212200000_species_review.sql` adds the `species_submission_queue` view (team only) over dives' hand-entered sightings with `submitForReview = true`. Reviewer accounts can go through it in the app (Profile > Review Submissions, 2026-12-24); decisions are kept in `species_reviews`, and a sighting that is renamed is queued again. Publishing accepted names as public sightings comes later.

## Later

- PISCO fish transects seem to log every species at every survey, so their counts look inflated. To fix.
- A daily or weekly hand check per species (photos, names, status).
- ID help.
- More areas and groups.

## Month reports outside the bundled places (2026-12-13)

The bundled list carries month reports only for its own places: Catalina and every registry dive site, 20 km around each. A dive anywhere else looks its species up live when the species page opens (`SpeciesReportsService`): the same iNaturalist histograms and OBIS circle query as `scripts/species/pull-group.py`, for that one species, cached on the device for 30 days and shown from the cache when offline. The life list opens a species at the place it was last logged. Range maps that cross the date line are drawn in one piece (`SpeciesRange.dateLineCut`), and wide ranges are centred on the range rather than on Greenwich.

## Rays (2026-12-14)

111 rays, skates, guitarfish, sawfish and electric rays (iNaturalist Batoidea 448201, WoRMS 368409), pulled with `pull-group.py` for every dive site plus the hand-made Catalina area, then `pull-extra.py` for more photo candidates, descriptions and IUCN statuses. Photos were checked by hand: egg cases, landed, handled and dead animals are left out; 18 rays have no free live photo yet (`needsPhoto`). Renamed species OBIS doesn't know under the new id fall back to WoRMS synonyms (Caliraja inornata, C. rhina). Eleven rays have no English Wikipedia article and seven no IUCN status under their current name; they show none. Myliobatis tenuicaudata has no WoRMS record under that name and is left out.

## Octopus, squid and cuttlefish (2026-12-15)

114 cephalopods (iNaturalist Cephalopoda 47459, WoRMS 11707), category `cephalopods`, same flow as rays. Its symbol is the app's own octopus icon (asset `SpeciesOctopus`, since SF Symbols has none): a category's `systemImage` names an app asset when one exists by that name, else an SF Symbol. Photos checked by hand; besides dead, landed and handled animals, cuttlebones, empty argonaut, nautilus and Spirula shells and egg masses are left out. 37 have no free live photo yet (mostly deep-water squids, argonauts, blanket octopuses and cuttlefish known mostly from cuttlebones). 17 have no description and 15 no IUCN status under their current name. Left out: Pinnoctopus cuvierii (no WoRMS record under that name) and Octopus hawaiiensis (no OBIS records, so no range). Species with no English common name show their scientific name.

## Seals, dolphins and whales (2026-12-15)

66 marine mammals in category `mammals`, pulled as three groups into `pulled/cetaceans.json` (iNaturalist Cetacea 152871 / WoRMS 2688), `pinnipeds.json` (iNaturalist Phocoidea 372843, which iNaturalist uses for pinnipeds / WoRMS Pinnipedia 148736) and `sirenians.json` (46306 / 159502), merged into one `site-reports/mammals.json`. Stranded, dead and handled animals are left out of the photos. Pacific white-sided and dusky dolphins are under the new genus Aethalodelphis on iNaturalist; `pull-group.py`'s WORMS_NAMES map looks them up under WoRMS's names (Sagmatias obliquidens, Lagenorhynchus obscurus). Two beaked whales have no free live photo; Tamanend's bottlenose dolphin has no IUCN status yet. Sea otters (Enhydra lutris, iNaturalist genus 41859 / WoRMS 242597, `pulled/seaotters.json`) were added on Serge's ask (2026-12-15).

## Jellyfish (2026-12-15)

93 species in category `jellies` (own icon, asset `SpeciesJellyfish`), from four pulls merged into `site-reports/jellies.json`: `scyphozoa` (true jellies, iNaturalist 48332 / WoRMS 135220), `cubozoa` (box jellies, 68095 / 135219), `siphonophorae` (Portuguese man o' war and other siphonophores, 152823 / 1371) and `porpitidae` (blue button, by-the-wind sailor, 59692 / 20790). Most jellyfish photos online are beached animals; photos were checked by hand and beached, held and container shots left out, so 15 species (mostly deep-water siphonophores) have none. Nearly all jellyfish have no IUCN assessment and show none. Left out: Cyanea mjobergi (no WoRMS record) and Aurelia maldivensis (no OBIS records, so no range).

## Eels (2026-12-15)

149 species in category `eels` (own icon, asset `SpeciesEel`), from three pulls merged into `site-reports/eels.json`: `morays` (Muraenidae, iNaturalist 47313 / WoRMS 125431), `congridae` (conger and garden eels, 85709 / 125427) and `ophichthidae` (snake and worm eels, 49249 / 125434). Photos were checked by hand: fishing catches, held eels, nets, buckets and tanks are left out, so 30 species have no photo yet (a top-up of candidates is pulled for them). Left out: Gymnothorax cinerascens (no WoRMS record). From now on `pull-group.py` pauses 3 hours when iNaturalist answers 429 (Serge, 2026-12-15).

## Nudibranchs and sea slugs (2026-12-18)

1,272 species in category `nudibranchs` (own icon, asset `SpeciesNudibranch`), from five pulls merged into `site-reports/nudibranchs.json`: `nudibranchia` (iNaturalist 47113 / WoRMS 1762), `cephalaspidea` (headshield and bubble snails, 49784 / 154), `sacoglossa` (sap-sucking slugs, 47801 / 167), `aplysiida` (sea hares, 775804 / 1058953) and `pleurobranchida` (side-gilled slugs, 775833 / 1059020). Photos were checked by hand from contact sheets (up to 5 candidates each): empty shells, specimen and microscope shots, slugs in hands, dishes or tanks, and beached animals are left out, so 214 have no photo (the blue dragon among them: nearly every free photo is stranded). About half have no English common name and show their Latin name. None has an IUCN status. 30 were skipped (no WoRMS record or no range).

## Crabs, lobsters and shrimp (2026-12-18)

1,219 species in category `crustaceans` (own icon, asset `SpeciesCrab`), from two pulls merged into `site-reports/crustaceans.json`: `decapoda` (crabs, lobsters, shrimp, hermit crabs) and `stomatopoda` (mantis shrimp). Photos were checked by hand from contact sheets (up to 5 candidates each): animals in hands, nets, traps, buckets, dishes and tanks, market and catch shots, molts, dead and beached animals, and specimen shots are left out, so 343 have no photo yet (the American lobster among them: every candidate was held or caught). 767 have no English Wikipedia description and 1,170 have no IUCN status. `Species.json` is now about 43 MB; it loads in the background at launch.

## Sea stars, urchins and sea cucumbers (2026-12-19)

555 species in category `echinoderms` (own icon, asset `SpeciesStar`), from one pull (`echinodermata`: sea stars, brittle and basket stars, feather stars, urchins, sand dollars, sea cucumbers) in `site-reports/echinoderms.json`. Photos were checked by hand from contact sheets: animals in hands, tanks and dishes, empty tests (bare sand dollar and urchin skeletons), beached and dead animals, and specimen shots are left out, so 119 have no photo yet (most are sand dollars and heart urchins, whose free photos are nearly all empty tests). 221 have no description. Common names that iNaturalist lower-cases were fixed by hand where they hold a place name (Red Sea, Western Indian Ocean, Galápagos).

## Corals and anemones (2026-12-23)

859 species in category `corals` (own icon, asset `SpeciesCoral`), from one pull (`anthozoa`: hard and soft corals, sea fans and whips, black corals, sea pens, anemones, tube anemones, corallimorphs and zoanthids) in `site-reports/corals.json`. Photos were checked by hand from contact sheets: colonies held in hands, tanks and dishes, beached sea pens and sea pansies, bare or bleached skeletons, specimen shots and frames with colour charts are left out, so 187 have no photo yet. 478 have no description. Common names that iNaturalist lower-cases were fixed by hand where they hold a place name (San Francisco, Fiji, Indo-Pacific, Hana, McPeak).

## Sponges (2026-12-23)

558 species in category `sponges` (own icon, asset `SpeciesSponge`), from one pull (`porifera`) in `site-reports/sponges.json`. Photos were checked by hand from contact sheets: sponges held in hands or dishes, washed-up pieces, dried bath sponges and specimen shots are left out, so 121 have no photo yet. 425 have no description, since few sponges have an English Wikipedia article.

## Kelp, seaweed and seagrass (2026-12-24)

748 species in category `algae` (own icon, asset `SpeciesKelp`), from nine pulls merged into `site-reports/algae.json`: brown algae (`phaeophyceae`), seagrasses (`zosteraceae`, `posidoniaceae`, `cymodoceaceae`, `thalassia`, `halophila`, `enhalus`), green algae (`chlorophyta`) and red algae (`rhodophyta`). Four species that iNaturalist lists under two names were merged into one entry. Photos were checked by hand from contact sheets: seaweed held in hands, washed-up beach wrack, herbarium sheets, specimens on white or with rulers, microscope shots and dead (white) coralline algae are left out, so 269 have no photo yet. 526 have no description, since few seaweeds have an English Wikipedia article.

## Fish (2026-12-28)

2,921 ray-finned fish in category `fish` (SF Symbol `fish`), from one pull (`actinopterygii`, iNaturalist 47178 / WoRMS 10194) into `site-reports/fish.json`, seen at 183 of the 186 dive sites. Eels already in the app were skipped, and the 7 other eels the pull found (freshwater eels, a witch eel, a spaghetti eel) went to `eels` (2026-12-30). The fish pull also reports eels at each site: `make-species.py` files every report row under its species' own group, so eels show only under Eels. Nine species that iNaturalist lists under two names were merged into one entry, with the other names kept as `otherNames`. A few well-known names that differ from iNaturalist's are added as other names so search finds them (ocean sunfish, humphead wrasse, clownfish, goliath grouper). Place names that the merge lower-cased were fixed by hand (Red Sea, Coral Sea, Lord Howe, KwaZulu-Natal, Mauritius, Cayman, Irish, Moses, Maori, Picasso). Photos were checked by hand from 137 contact sheets: caught, held, landed, market, bucket, net, aquarium and dead fish are left out, so 354 have no photo yet. 525 have no description and 421 no IUCN status yet. The fish data is over 40 MB, so it is written as `Species-fish-1.json` and `Species-fish-2.json`.

## Mollusks (2026-12-31)

Serge asked for a group for mollusks and abalone (2026-12-30), its own group rather than Other. Category `mollusks` ("Mollusks", own icon, asset `SpeciesShell`, a scallop drawn for the app). Snails come first, from one pull (`gastropoda`, iNaturalist 47114 / WoRMS 101) into `site-reports/mollusks.json`, seen at 184 of the 188 dive sites. Clams, scallops and oysters (`bivalvia`, 47584 / 105) and chitons (`polyplacophora`, 47429 / 55) are pulled next and join the same group.

- Sea slugs already in Nudibranchs & Sea Slugs were skipped, and so were land snails and the sea slug orders (Nudibranchia, Cephalaspidea, Sacoglossa, Aplysiida, Pleurobranchida, Stylommatophora). Freshwater snails that turned up near sites were left out by hand (Lymnaea stagnalis, Potamopyrgus antipodarum, Tatea huonensis, Clithon, Neripteron, Vittina). Salt-marsh and shore snails (Melampus, Truncatella, nerites) stay.
- Photos were checked by hand from 59 contact sheets: empty shells, held shells, shells on grids or next to rulers, specimen and museum shots, hermit crabs in shells and egg capsules are left out. 921 of 1,400 snails have a live photo; the rest have none yet.
- Place names the merge lower-cased were fixed by hand (Chinese-hat, Glory-of-the-Atlantic, Sword of Venus, McGinty's). Commercial top shell also answers to "Trochus".
- Bivalves (2027-01-01): 584 clams, scallops, oysters, mussels, pen shells and giant clams from the `bivalvia` pull. Freshwater mussels and clams were left out before photo checks (order Unionida; families Sphaeriidae, Cyrenidae, Dreissenidae, Margaritiferidae, Hyriidae, Etheriidae, Iridinidae, Mycetopodidae). Most free bivalve photos are empty beach shells, so only live animals in place (underwater, in a reef or mudflat, siphons showing) were kept: 168 of 584 have a photo, the rest have none yet. Casing fixed by hand: San Diego scallop, Doc Bale's ark, Elongated cockle, Galápagos cowry helmet, Father Englert's cowrie, Rapa Nui stromb. Tridacna gigas is listed as "Giant clam" (its iNaturalist name "Gigas giant clam" still finds it).
- Chitons (2027-01-01): 118 from the `polyplacophora` pull; 93 have a live photo (specimen plates, held and loose-valve shots left out).
- Range fix: OBIS had a few far-off American eel records (inland and Pacific cells), which put that Atlantic eel "in range" in California. Those four cells (9q, 9t, 9m, 9s) are removed from its grid in `source.json`.
