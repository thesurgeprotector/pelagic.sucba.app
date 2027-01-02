import Foundation
import Testing
@testable import PelagicKit

/// The species list spec (Serge, 2026-12-12): bundled data, search, the
/// site list's data steps, the "likely" label and the life list. Other
/// platforms should port these as they are.
struct SpeciesTests {
    let db = SpeciesDatabase.bundled
    let catalina = Coordinate(latitude: 33.39, longitude: -118.42)
    let horn = "worms:276694"
    let green = "worms:137206"

    // MARK: Bundled data

    @Test func speciesLoadFromSeparateFiles() throws {
        let main = #"{"version":1,"pulled":"x","categories":[],"species":[],"areas":[],"parts":["Species-a","Species-b"]}"#
        let files = ["Species": main, "Species-a": #"{"species":[]}"#, "Species-b": #"{"species":[]}"#]
        var read: [String] = []
        let db = try SpeciesDatabase.load { name in
            read.append(name)
            return Data(try #require(files[name]).utf8)
        }
        #expect(read == ["Species", "Species-a", "Species-b"])
        #expect(db.parts == nil)
        #expect(throws: (any Error).self) { try SpeciesDatabase.load { _ in throw SpeciesDatabase.LoadError.missing } }
    }

    @Test func bundledDatabaseLoads() throws {
        let loaded = try SpeciesDatabase.loadBundled()
        #expect(loaded.parts == nil)
        #expect(loaded.species.count == 10871)
        #expect(loaded.species.filter { $0.category == "sharks" }.count == 90)
        #expect(loaded.species.filter { $0.category == "turtles" }.count == 7)
        #expect(loaded.species.filter { $0.category == "rays" }.count == 111)
        #expect(loaded.species.filter { $0.category == "cephalopods" }.count == 114)
        #expect(loaded.species.filter { $0.category == "mammals" }.count == 67)
        #expect(loaded.species.filter { $0.category == "jellies" }.count == 93)
        #expect(loaded.species.filter { $0.category == "eels" }.count == 156)
        #expect(loaded.species.filter { $0.category == "nudibranchs" }.count == 1272)
        #expect(loaded.species.filter { $0.category == "crustaceans" }.count == 1219)
        #expect(loaded.species.filter { $0.category == "echinoderms" }.count == 555)
        #expect(loaded.species.filter { $0.category == "corals" }.count == 859)
        #expect(loaded.species.filter { $0.category == "sponges" }.count == 558)
        #expect(loaded.species.filter { $0.category == "mollusks" }.count == 2101)
        #expect(loaded.categories.first?.id == "sharks")
        #expect(loaded.categories.last?.id == "other")
        #expect(loaded.categories.contains { $0.id == "turtles" && $0.name == "Sea Turtles" })
        #expect(loaded.areas.first?.id == "catalina-island-ca")
        // One reports area per registry dive site that has turtle reports.
        #expect(loaded.areas.count > 150)
        #expect(loaded.areas.contains { $0.id == "6bb99db3-821d-56ca-b390-9c56b254f8d5" && $0.name == "Barracuda Point" })
    }

    @Test func everySpeciesIsComplete() {
        for profile in db.species {
            #expect(profile.id == "worms:\(profile.aphiaID)")
            #expect(!profile.scientificName.isEmpty && !profile.commonName.isEmpty)
            #expect(db.category(id: profile.category) != nil)
            // Some newly described or renamed rays have no English Wikipedia
            // article or no IUCN status under their current name yet: they
            // show none rather than a guess. Sharks and turtles have both.
            // Jellyfish are rarely assessed by the IUCN, so most have no status.
            if !["rays", "cephalopods", "mammals", "jellies", "eels", "nudibranchs", "crustaceans", "echinoderms", "corals", "sponges", "algae", "fish", "mollusks"].contains(profile.category) {
                #expect(profile.iucn != nil)
                #expect(!profile.description.isEmpty)
            }
            #expect(!profile.range.isEmpty)
            // Live photos only, at most three, each credited and licensed;
            // a species without one says why.
            #expect(profile.photos.count <= 3)
            #expect(!profile.photos.isEmpty || profile.needsPhoto != nil)
            for photo in profile.photos {
                #expect(["CC0", "CC BY 4.0", "CC BY-SA 4.0", "Public domain"].contains(photo.license))
            }
        }
    }

    @Test func almostEveryRayHasAStatusAndDescription() {
        let rays = db.species.filter { $0.category == "rays" }
        #expect(rays.filter { $0.iucn == nil }.count <= 7)
        #expect(rays.filter { $0.description.isEmpty }.count <= 11)
    }

    @Test func almostEveryCephalopodHasAStatusAndDescription() {
        let cephalopods = db.species.filter { $0.category == "cephalopods" }
        #expect(cephalopods.filter { $0.iucn == nil }.count <= 15)
        #expect(cephalopods.filter { $0.description.isEmpty }.count <= 17)
    }

    @Test func cephalopodsAtDiveSites() throws {
        // Catalina in December: the lesser two-spot octopus is the most reported.
        let catalinaArea = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let december = SpeciesSiteList.make(area: catalinaArea, category: "cephalopods", month: 12, database: db)
        #expect(december.entries.first?.profile.commonName == "Lesser two-spot octopus")
        #expect(db.findSpecies("blue-ringed").map(\.commonName).contains("Greater blue-ringed octopus"))
        #expect(db.findSpecies("blue ringed").map(\.commonName).contains("Greater blue-ringed octopus"))
        // Names that start with the query come before later-word matches.
        let names = db.findSpecies("l", limit: 20000).map(\.commonName)
        let lemon = try #require(names.firstIndex(of: "Lemon shark"))
        let longarm = try #require(names.firstIndex(of: "Atlantic longarm octopus"))
        #expect(lemon < longarm)
        #expect(db.findSpecies("mimic", category: "cephalopods").first?.scientificName == "Thaumoctopus mimicus")
    }

    @Test func marineMammals() throws {
        let mammals = db.species.filter { $0.category == "mammals" }
        #expect(mammals.allSatisfy { !$0.description.isEmpty })
        #expect(mammals.filter { $0.iucn == nil }.count <= 1)
        // Catalina in December: California sea lions lead the confirmed
        // sightings, then Risso's dolphins.
        let catalinaArea = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let december = SpeciesSiteList.make(area: catalinaArea, category: "mammals", month: 12, database: db)
        let names = december.entries.map(\.profile.commonName)
        #expect(names.first == "California sea lion")
        #expect(names.contains("Risso's dolphin"))
        // Renamed dolphins are found by their common names.
        #expect(db.findSpecies("dusky").map(\.commonName).contains("Dusky dolphin"))
        #expect(db.findSpecies("white-sided").map(\.commonName).contains("Pacific white-sided dolphin"))
        #expect(db.findSpecies("manatee").first?.commonName == "West Indian manatee")
        #expect(db.findSpecies("sea otter").first?.scientificName == "Enhydra lutris")
    }

    @Test func jellyfish() {
        let jellies = db.species.filter { $0.category == "jellies" }
        #expect(jellies.filter { $0.description.isEmpty }.count <= 19)
        #expect(db.findSpecies("man o' war").map(\.scientificName).contains("Physalia physalis"))
        #expect(db.findSpecies("box jelly").count >= 3)
        #expect(db.findSpecies("moon jelly").map(\.scientificName).contains("Aurelia aurita"))
        #expect(db.category(id: "jellies")?.systemImage == "SpeciesJellyfish")
    }

    @Test func eels() throws {
        let eels = db.species.filter { $0.category == "eels" }
        #expect(eels.filter { $0.description.isEmpty }.count <= 6)
        #expect(eels.filter { $0.iucn == nil }.count <= 5)
        #expect(db.findSpecies("ribbon eel").first?.scientificName == "Rhinomuraena quaesita")
        #expect(db.findSpecies("green moray").first?.scientificName == "Gymnothorax funebris")
        #expect(db.findSpecies("garden eel").count >= 5)
        #expect(db.findSpecies("snowflake").map(\.scientificName).contains("Echidna nebulosa"))
        #expect(db.category(id: "eels")?.systemImage == "SpeciesEel")
        // Catalina: the California moray is the eel divers report there.
        let catalinaArea = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let list = SpeciesSiteList.make(area: catalinaArea, category: "eels", month: 12, database: db)
        #expect(list.entries.contains { $0.profile.commonName == "California moray" })
        // Freshwater eels (Anguillidae) are eels too, not fish.
        #expect(db.profile(named: "American eel")?.category == "eels")
        // An Atlantic eel: stray far-off records don't put it in California.
        #expect(db.profile(named: "American eel")?.range.level(near: catalina) == nil)
        // The fish pull also reported eels: they show only under Eels.
        let fish = SpeciesSiteList.make(area: catalinaArea, category: "fish", month: 12, database: db, limit: 500)
        #expect(!fish.entries.contains { $0.profile.commonName == "California moray" })
    }

    @Test func everyReportSitsInItsSpeciesGroup() {
        for area in db.areas {
            for (category, rows) in area.categories {
                for row in rows {
                    #expect(db.profile(id: row.species)?.category == category, "\(area.name): \(row.species) under \(category)")
                }
            }
        }
    }

    @Test func seaSlugs() {
        let slugs = db.species.filter { $0.category == "nudibranchs" }
        // Sea slugs are almost never assessed by the IUCN, and many have
        // no English common name: those show their Latin name.
        #expect(slugs.filter { $0.description.isEmpty }.count <= 360)
        #expect(db.findSpecies("spanish dancer").map(\.scientificName).contains("Hexabranchus sanguineus"))
        #expect(db.findSpecies("sea bunny").first?.scientificName == "Jorunna parva")
        #expect(db.findSpecies("sea swallow").map(\.scientificName).contains("Glaucus atlanticus"))
        #expect(db.findSpecies("blue dragon").map(\.scientificName).contains("Pteraeolidia semperi"))
        #expect(db.findSpecies("Chromodoris annae").first?.commonName == "Anna's chromodoris")
        #expect(db.category(id: "nudibranchs")?.systemImage == "SpeciesNudibranch")
    }

    @Test func crabsLobstersAndShrimp() throws {
        let crustaceans = db.species.filter { $0.category == "crustaceans" }
        // Few crabs and shrimp are assessed by the IUCN or have an English
        // Wikipedia article; those show no status or description.
        #expect(crustaceans.filter { $0.description.isEmpty }.count <= 770)
        #expect(crustaceans.filter { !$0.photos.isEmpty }.count >= 870)
        #expect(db.findSpecies("peacock mantis").first?.scientificName == "Odontodactylus scyllarus")
        #expect(db.findSpecies("harlequin shrimp").first?.scientificName == "Hymenocera picta")
        #expect(db.findSpecies("coconut crab").first?.scientificName == "Birgus latro")
        #expect(db.findSpecies("sally lightfoot").first?.scientificName == "Grapsus grapsus")
        #expect(db.findSpecies("cleaner shrimp").count >= 4)
        #expect(db.findSpecies("spiny lobster").count >= 10)
        #expect(db.category(id: "crustaceans")?.systemImage == "SpeciesCrab")
        // Catalina in December: striped shore crabs (13 confirmed reports)
        // edge out California spiny lobsters (12); both make the list.
        let catalinaArea = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let list = SpeciesSiteList.make(area: catalinaArea, category: "crustaceans", month: 12, database: db)
        let names = list.entries.map(\.profile.commonName)
        #expect(names.first == "Striped shore crab")
        #expect(names.contains("California spiny lobster"))
    }

    @Test func seaStarsUrchinsAndCucumbers() {
        let echinoderms = db.species.filter { $0.category == "echinoderms" }
        #expect(echinoderms.filter { $0.description.isEmpty }.count <= 225)
        #expect(echinoderms.filter { !$0.photos.isEmpty }.count >= 430)
        #expect(db.findSpecies("bat star").first?.scientificName == "Patiria miniata")
        #expect(db.findSpecies("sunflower sea star").first?.scientificName == "Pycnopodia helianthoides")
        #expect(db.findSpecies("crown-of-thorns").count >= 4)
        #expect(db.findSpecies("sand dollar").count >= 4)
        #expect(db.findSpecies("Red Sea fire urchin").first?.scientificName == "Asthenosoma marisrubri")
        #expect(db.category(id: "echinoderms")?.systemImage == "SpeciesStar")
    }

    @Test func coralsAndAnemones() {
        let corals = db.species.filter { $0.category == "corals" }
        #expect(corals.filter { $0.description.isEmpty }.count <= 480)
        #expect(corals.filter { !$0.photos.isEmpty }.count >= 670)
        #expect(db.findSpecies("elkhorn coral").first?.scientificName == "Acropora palmata")
        #expect(db.findSpecies("staghorn coral").first?.scientificName == "Acropora cervicornis")
        #expect(db.findSpecies("giant green anemone").first?.scientificName == "Anthopleura xanthogrammica")
        #expect(db.findSpecies("bubble-tip anemone").first?.scientificName == "Entacmaea quadricolor")
        #expect(db.findSpecies("brain coral").count >= 4)
        #expect(db.category(id: "corals")?.systemImage == "SpeciesCoral")
    }

    @Test func sponges() {
        let sponges = db.species.filter { $0.category == "sponges" }
        #expect(sponges.filter { $0.description.isEmpty }.count <= 430)
        #expect(sponges.filter { !$0.photos.isEmpty }.count >= 430)
        #expect(db.findSpecies("giant barrel sponge").first?.scientificName == "Xestospongia muta")
        #expect(db.findSpecies("yellow tube sponge").first?.scientificName == "Aplysina fistularis")
        #expect(db.findSpecies("orange puffball").first?.scientificName == "Tethya citrina")
        #expect(db.findSpecies("barrel sponge").count >= 3)
        #expect(db.category(id: "sponges")?.systemImage == "SpeciesSponge")
    }

    @Test func kelpSeaweedAndSeagrass() {
        let algae = db.species.filter { $0.category == "algae" }
        #expect(algae.count == 748)
        #expect(algae.filter { $0.description.isEmpty }.count <= 530)
        #expect(algae.filter { !$0.photos.isEmpty }.count >= 470)
        #expect(db.findSpecies("giant kelp").first?.scientificName == "Macrocystis pyrifera")
        #expect(db.findSpecies("bull kelp").first?.scientificName == "Nereocystis luetkeana")
        #expect(db.findSpecies("eelgrass").first?.scientificName == "Zostera marina")
        #expect(db.findSpecies("neptune grass").first?.scientificName == "Posidonia oceanica")
        #expect(db.findSpecies("kelp").count >= 5)
        // A one-word search lists species that are one first: kelps before kelp crabs.
        #expect(db.findSpecies("kelp").first?.category == "algae")
        #expect(db.findSpecies("manatee").last?.commonName == "Manatee grass")
        #expect(db.category(id: "algae")?.systemImage == "SpeciesKelp")
    }

    @Test func mollusks() throws {
        let mollusks = db.species.filter { $0.category == "mollusks" }
        #expect(mollusks.count == 2101)
        #expect(mollusks.filter { !$0.photos.isEmpty }.count >= 1170)
        #expect(db.findSpecies("red abalone").first?.scientificName == "Haliotis rufescens")
        #expect(db.findSpecies("abalone").count >= 10)
        #expect(db.findSpecies("abalone").first?.category == "mollusks")
        #expect(db.findSpecies("tiger cowrie").first?.scientificName == "Cypraea tigris")
        #expect(db.findSpecies("flamingo tongue").first?.scientificName == "Cyphoma gibbosum")
        #expect(db.findSpecies("cowrie").count >= 20)
        // Bivalves: giant clams, scallops, oysters and mussels.
        #expect(db.findSpecies("giant clam").first?.scientificName == "Tridacna gigas")
        #expect(db.findSpecies("scallop").count >= 10)
        #expect(db.findSpecies("California mussel").first?.scientificName == "Mytilus californianus")
        #expect(db.findSpecies("Freshwater pearl mussel").isEmpty)
        // Chitons.
        #expect(db.findSpecies("gumboot chiton").first?.scientificName == "Cryptochiton stelleri")
        // Sea slugs keep their own group; freshwater snails are left out.
        #expect(db.profile(named: "Spanish dancer")?.category == "nudibranchs")
        #expect(db.findSpecies("Lymnaea stagnalis").isEmpty)
        #expect(db.category(id: "mollusks")?.systemImage == "SpeciesShell")
        // Catalina: abalone, snails and limpets reported there list under Mollusks.
        let catalinaArea = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let list = SpeciesSiteList.make(area: catalinaArea, category: "mollusks", month: 12, database: db)
        #expect(list.entries.count == 5)
    }

    @Test func rayFinnedFish() {
        let fish = db.species.filter { $0.category == "fish" }
        #expect(fish.count == 2921)
        #expect(fish.filter { $0.description.isEmpty }.count <= 530)
        #expect(fish.filter { !$0.photos.isEmpty }.count >= 2560)
        #expect(db.findSpecies("garibaldi").first?.scientificName == "Hypsypops rubicundus")
        #expect(db.findSpecies("great barracuda").first?.scientificName == "Sphyraena barracuda")
        #expect(db.findSpecies("mandarinfish").first?.scientificName == "Synchiropus splendidus")
        // Well-known names that differ from the listed one are other names.
        #expect(db.findSpecies("ocean sunfish").first?.scientificName == "Mola mola")
        #expect(db.findSpecies("humphead wrasse").first?.scientificName == "Cheilinus undulatus")
        #expect(db.findSpecies("clownfish").map(\.scientificName).contains("Amphiprion ocellaris"))
        #expect(db.findSpecies("red sea anemonefish").first?.commonName == "Red Sea anemonefish")
        #expect(db.findSpecies("grouper").count >= 20)
        // Fish split into parts under GitHub's file size limit.
        #expect(db.category(id: "fish")?.systemImage == "fish")
    }

    @Test func raysAtDiveSites() throws {
        // Catalina in December: Haller's round ray is the most reported.
        let catalinaArea = try #require(db.areas.first { $0.id == "catalina-island-ca" })
        let december = SpeciesSiteList.make(area: catalinaArea, category: "rays", month: 12, database: db)
        #expect(december.entries.first?.profile.commonName == "Haller's round ray")
        // Barracuda Point, Sipadan: bluespotted fantail ray tops the list.
        let sipadan = try #require(db.areas.first { $0.id == "6bb99db3-821d-56ca-b390-9c56b254f8d5" })
        let list = SpeciesSiteList.make(area: sipadan, category: "rays", month: 12, database: db)
        #expect(list.entries.first?.profile.commonName == "Bluespotted fantail ray")
        #expect(db.findSpecies("manta").map(\.commonName).contains("Reef manta ray"))
        #expect(db.findSpecies("bat ray").first?.scientificName == "Myliobatis californica")
    }

    @Test func noNonCommercialLicences() {
        // The app has a paid tier, so NC licences are never used.
        #expect(!db.species.flatMap(\.photos).contains { $0.license.contains("NC") })
    }

    @Test func greenTurtleStatusFollowsTheRedList() throws {
        let turtle = try #require(db.profile(id: green))
        #expect(turtle.iucn == .leastConcern)
        #expect(try #require(db.profile(id: "worms:105820")).iucn == .criticallyEndangered)
        #expect(IUCNStatus.vulnerable.isThreatened && !IUCNStatus.leastConcern.isThreatened)
    }

    // MARK: Search

    @Test func searchFindsCommonOtherAndScientificNames() {
        // "Horn" alone also finds horn snails and horn corals, A to Z.
        #expect(db.findSpecies("horn").map(\.id).contains(horn))
        #expect(db.findSpecies("horn shark").first?.id == horn)
        #expect(db.findSpecies("horn shark").map(\.commonName).contains("Mexican horn shark"))
        #expect(db.findSpecies("HETERODONTUS").map(\.id).contains(horn))
        #expect(db.findSpecies("tope").map(\.commonName) == ["School shark"])
        #expect(db.findSpecies("turtle", category: "turtles").count == 7)
        #expect(db.findSpecies("turtle", category: "sharks").isEmpty)
        #expect(db.findSpecies("").isEmpty)
    }

    @Test func commonNameMatchesComeFirst() throws {
        // Common names starting "l" come before Latin-only matches
        // ("Lamna ditropis" is the salmon shark).
        let names = db.findSpecies("l", limit: 20000).map(\.commonName)
        #expect(Array(names.prefix(3)) == ["Labiate stromb", "Lace coral", "Lace klipfish"])
        let salmon = try #require(names.firstIndex(of: "Salmon shark"))
        let lemon = try #require(names.firstIndex(of: "Lemon shark"))
        #expect(salmon > lemon)
    }

    @Test func profileByExactName() {
        #expect(db.profile(named: "horn shark")?.id == horn)
        #expect(db.profile(named: "Chelonia mydas")?.id == green)
        #expect(db.profile(named: "Horn") == nil)
    }

    @Test func databaseIsTheDivePageCatalog() {
        let catalog: any SpeciesCatalog = db
        #expect(catalog.search("green", limit: 5).allSatisfy { $0.hasPrefix("Green") })
        #expect(catalog.search("green", limit: 100).contains("Green sea turtle"))
    }

    // MARK: Areas

    @Test func areaByPinOrByName() {
        #expect(db.area(for: DiveLocation(coordinate: Coordinate(latitude: 33.34, longitude: -118.33)))?.id == "catalina-island-ca")
        #expect(db.area(for: DiveLocation(coordinate: Coordinate(latitude: 32.7, longitude: -117.2))) == nil)
        #expect(db.area(for: DiveLocation(siteName: "Casino Point", city: "Avalon", countryCode: "US"))?.id == "catalina-island-ca")
        #expect(db.area(for: DiveLocation(siteName: "Catalina wreck", countryCode: "SB")) == nil)
        #expect(db.area(for: DiveLocation()) == nil)
    }

    @Test func distance() {
        let km = SpeciesDatabase.distanceKm(catalina, Coordinate(latitude: 33.39, longitude: -118.0))
        #expect(abs(km - 39.0) < 1)
    }

    // MARK: Site list

    private var area: SpeciesArea { db.areas[0] }

    @Test func sharksInDecemberNeedSurveyRecords() {
        let list = SpeciesSiteList.make(area: area, category: "sharks", month: 12, database: db)
        #expect(list.step == .survey)
        #expect(list.stepTotals[.confirmed] == 7)
        #expect(list.stepTotals[.allSightings] == 7)
        #expect(list.stepTotals[.survey] == 12)
        #expect(list.stepTotals[.yearRound] == nil)
        #expect(list.entries.map(\.profile.commonName) == ["Horn shark", "Pacific angelshark", "Leopard shark", "Swell shark", "Brown smooth-hound"])
        #expect(list.entries.map(\.count) == [7, 2, 1, 1, 1])
    }

    @Test func sharksInAugustAreEnoughWithSightings() {
        let list = SpeciesSiteList.make(area: area, category: "sharks", month: 8, database: db)
        #expect(list.step == .confirmed)
        #expect(list.entries.first?.profile.id == horn)
        #expect(list.entries.count <= SpeciesSiteList.limit)
    }

    @Test func turtlesInDecemberGoYearRound() {
        let list = SpeciesSiteList.make(area: area, category: "turtles", month: 12, database: db)
        #expect(list.step == .yearRound)
        #expect(list.isYearRound)
        #expect(list.stepTotals[.survey] == 1)
        #expect(list.stepTotals[.yearRound] == 30)
        let reported = list.entries.filter { !$0.inRangeOnly }
        #expect(reported.map(\.count).sorted(by: >) == [26, 2, 1, 1])
        #expect(reported.first { $0.count == 26 }?.profile.id == green)
        // The fifth is a turtle whose range covers Catalina.
        #expect(list.entries.count == SpeciesSiteList.limit)
        #expect(list.entries.filter(\.inRangeOnly).count == 1)
        #expect(list.entries.filter(\.inRangeOnly).allSatisfy { $0.rangeLevel != nil && $0.likelihood != .likely })
    }

    @Test func registrySiteUsesItsOwnReports() throws {
        let siteID = try #require(UUID(uuidString: "6bb99db3-821d-56ca-b390-9c56b254f8d5"))
        let location = DiveLocation(siteName: "Barracuda Point", siteID: siteID, coordinate: Coordinate(latitude: 4.115, longitude: 118.629))
        let area = try #require(db.area(for: location))
        #expect(area.name == "Barracuda Point")
        let list = SpeciesSiteList.make(area: area, point: location.coordinate!, category: "turtles", month: 12, database: db)
        #expect(list.step == .confirmed)
        #expect(list.entries.prefix(2).map(\.profile.commonName) == ["Green sea turtle", "Hawksbill sea turtle"])
        #expect(list.entries.prefix(2).map(\.count) == [17, 4])
    }

    @Test func registrySiteSharks() throws {
        let area = try #require(db.areas.first { $0.id == "6bb99db3-821d-56ca-b390-9c56b254f8d5" })
        let list = SpeciesSiteList.make(area: area, point: area.center, category: "sharks", month: 12, database: db)
        #expect(list.step == .confirmed)
        #expect(list.entries.prefix(2).map(\.profile.commonName) == ["Whitetip reef shark", "Grey reef shark"])
    }

    @Test func placeWithoutReportsListsSpeciesInRange() {
        // Off Padre Island, Texas: no reports area, inside Kemp's ridley's range.
        let point = Coordinate(latitude: 27.6, longitude: -97.1)
        let list = SpeciesSiteList.make(area: nil, point: point, category: "turtles", month: 6, database: db)
        #expect(list.step == .range)
        #expect(!list.entries.isEmpty && list.entries.count <= SpeciesSiteList.limit)
        #expect(list.entries.allSatisfy { $0.inRangeOnly })
        #expect(list.entries.contains { $0.profile.commonName == "Kemp's ridley sea turtle" })
        #expect(!list.entries.contains { $0.profile.commonName == "Flatback sea turtle" })
    }

    @Test func diversOwnLogsJoinAtStepTwo() {
        // Three of the diver's own December horn sharks push step 2 to 10.
        let list = SpeciesSiteList.make(area: area, category: "sharks", month: 12, database: db, ownSightings: [horn: [12: 3]])
        #expect(list.step == .allSightings)
        #expect(list.entries.first?.count == 8)
    }

    @Test func emptyCategoryHasNoEntries() {
        let list = SpeciesSiteList.make(area: area, category: "other", month: 6, database: db)
        #expect(list.entries.isEmpty)
        #expect(list.step == .range)
    }

    // MARK: Likely

    @Test func likelihoodFollowsRangeAndThisMonthsReports() throws {
        let horn = try #require(db.profile(id: self.horn))
        func reports(sightings: Int = 0, unconfirmed: Int = 0, survey: Int = 0) -> AreaSpeciesReports {
            var r = AreaSpeciesReports(species: horn.id)
            r.sightings[11] = sightings; r.unconfirmed[11] = unconfirmed; r.survey[11] = survey
            return r
        }
        // In range: one official report (confirmed or survey) is enough...
        #expect(Likelihood.at(catalina, profile: horn, month: 12, reports: reports(sightings: 1)) == .likely)
        #expect(Likelihood.at(catalina, profile: horn, month: 12, reports: reports(survey: 1)) == .likely)
        // ...or three of any kind, the diver's own logs included.
        #expect(Likelihood.at(catalina, profile: horn, month: 12, reports: reports(unconfirmed: 3)) == .likely)
        #expect(Likelihood.at(catalina, profile: horn, month: 12, reports: reports(unconfirmed: 2), ownReports: 1) == .likely)
        // Otherwise possible, reported or not; other months don't count.
        #expect(Likelihood.at(catalina, profile: horn, month: 12, reports: reports(unconfirmed: 2)) == .possible)
        #expect(Likelihood.at(catalina, profile: horn, month: 12, reports: nil) == .possible)
        #expect(Likelihood.at(catalina, profile: horn, month: 11, reports: reports(sightings: 9)) == .possible)
        // The Rarely reported edge: possible with any report this month, else unlikely; never likely.
        let edge = SpeciesProfile(id: "worms:1", scientificName: "Test edge", commonName: "Edge", category: "sharks", aphiaID: 1,
                                  range: SpeciesRange(rare: [RangePolygon(outer: [.init(latitude: 33, longitude: -119), .init(latitude: 34, longitude: -119),
                                                                                  .init(latitude: 34, longitude: -118), .init(latitude: 33, longitude: -118)])]))
        #expect(Likelihood.at(catalina, profile: edge, month: 12, reports: nil) == .unlikely)
        #expect(Likelihood.at(catalina, profile: edge, month: 12, reports: nil, ownReports: 1) == .possible)
        #expect(Likelihood.at(catalina, profile: edge, month: 12, reports: AreaSpeciesReports(species: "worms:1", sightings: Array(repeating: 9, count: 12))) == .possible)
        // Outside the range: unlikely, however it's reported.
        #expect(Likelihood.at(Coordinate(latitude: 60, longitude: -40), profile: horn, month: 12, reports: reports(sightings: 50)) == .unlikely)
    }

    @Test func siteListLikelihoods() {
        let list = SpeciesSiteList.make(area: area, category: "sharks", month: 12, database: db)
        for entry in list.entries {
            let expected = Likelihood.at(catalina, profile: entry.profile, month: 12, reports: area.reports(for: entry.profile.id))
            #expect(entry.likelihood == expected)
        }
        // Species added only because the range covers the place have no
        // reports: possible in the Reported or Commonly reported range,
        // unlikely on the Rarely reported edge.
        let turtles = SpeciesSiteList.make(area: area, category: "turtles", month: 12, database: db)
        #expect(turtles.entries.filter(\.inRangeOnly).allSatisfy { $0.likelihood == ($0.rangeLevel == .rare ? .unlikely : .possible) })
    }

    @Test func likelySpeciesAlwaysComeFirst() throws {
        // Serge (2026-12-15): Likely, then Possible, then Unlikely, in every
        // site list, whatever the report counts.
        let sipadan = try #require(db.areas.first { $0.id == "6bb99db3-821d-56ca-b390-9c56b254f8d5" })
        for place in [area, sipadan] {
            for category in ["sharks", "rays", "turtles", "cephalopods"] {
                for month in [1, 6, 12] {
                    let order = SpeciesSiteList.make(area: place, category: category, month: month, database: db).entries.map(\.likelihood.order)
                    #expect(order == order.sorted(), "\(place.id) \(category) \(month)")
                }
            }
        }
    }

    @Test func pointInPolygonWithHole() {
        func c(_ lat: Double, _ lon: Double) -> Coordinate { Coordinate(latitude: lat, longitude: lon) }
        let square = RangePolygon(outer: [c(0, 0), c(0, 10), c(10, 10), c(10, 0)], holes: [[c(4, 4), c(4, 6), c(6, 6), c(6, 4)]])
        #expect(square.contains(c(2, 2)))
        #expect(!square.contains(c(5, 5)))
        #expect(!square.contains(c(12, 5)))
        let range = SpeciesRange(rare: [square], common: [RangePolygon(outer: [c(1, 1), c(1, 3), c(3, 3), c(3, 1)])])
        #expect(range.level(at: c(2, 2)) == .common)
        #expect(range.level(at: c(8, 8)) == .rare)
        #expect(range.level(at: c(20, 20)) == nil)
        // A pin just off the edge still finds the range nearby.
        #expect(range.level(near: c(10.03, 5), radiusKm: 10) == .rare)
    }

    @Test func monthUsesTheDivesTimeZone() {
        // 2026-01-01 05:00 UTC is still December 31 in California.
        let dive = DiveLog(startTime: ISO8601DateFormatter().date(from: "2026-01-01T05:00:00Z")!, timeZoneIdentifier: "America/Los_Angeles")
        #expect(dive.localMonth == 12)
    }

    // MARK: Sightings and life list

    @Test func oldSightingsDecode() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Sea turtle","count":2,"note":""}"#
        let sighting = try JSONDecoder().decode(SpeciesSighting.self, from: Data(json.utf8))
        #expect(sighting.speciesID == nil)
        #expect(!sighting.submitForReview)
        let round = try JSONDecoder().decode(SpeciesSighting.self, from: JSONEncoder().encode(SpeciesSighting(name: "Horn shark", speciesID: horn, submitForReview: true)))
        #expect(round.speciesID == horn && round.submitForReview)
    }

    @Test func lifeListCountsEachSpeciesOnce() throws {
        let t0 = ISO8601DateFormatter().date(from: "2026-06-01T17:00:00Z")!
        let first = DiveLog(startTime: t0, species: [SpeciesSighting(name: "Horn shark", count: 2, speciesID: horn), SpeciesSighting(name: "Garibaldi")])
        let second = DiveLog(startTime: t0.addingTimeInterval(86_400), species: [SpeciesSighting(name: "Horn shark", speciesID: horn), SpeciesSighting(name: " garibaldi ")])
        let third = DiveLog(startTime: t0.addingTimeInterval(2 * 86_400), species: [SpeciesSighting(name: "Green turtle", speciesID: green)])
        let entries = LifeList.entries(from: [third, first, second], database: db)
        #expect(entries.map(\.name) == ["Green sea turtle", "Garibaldi", "Horn shark"])
        let hornEntry = try #require(entries.first { $0.speciesID == horn })
        #expect(hornEntry.diveCount == 2)
        #expect(hornEntry.animalCount == 3)
        #expect(hornEntry.firstDiveID == first.id)
        #expect(hornEntry.lastSeen == second.startTime)
        let groups = LifeList.grouped(entries, database: db)
        #expect(groups.map(\.category.id) == ["sharks", "turtles", "other"])
    }

    @Test func emptyLifeList() {
        #expect(LifeList.entries(from: [], database: db).isEmpty)
        #expect(LifeList.grouped([], database: db).isEmpty)
    }

    @Test func ownSightingsCountOnlyLinkedSpeciesInTheArea() {
        let december = ISO8601DateFormatter().date(from: "2026-12-05T18:00:00Z")!
        let here = DiveLog(startTime: december, timeZoneIdentifier: "America/Los_Angeles", location: DiveLocation(coordinate: catalina),
                           species: [SpeciesSighting(name: "Horn shark", speciesID: horn), SpeciesSighting(name: "Something")])
        let elsewhere = DiveLog(startTime: december, location: DiveLocation(coordinate: Coordinate(latitude: 20, longitude: -87)),
                                species: [SpeciesSighting(name: "Horn shark", speciesID: horn)])
        let own = LifeList.ownSightings(in: area, dives: [here, elsewhere], database: db)
        #expect(own == [horn: [12: 1]])
    }

    @Test func speciesIsFree() {
        #expect(!ProFeature.allCases.map(\.rawValue).contains("species"))
    }
}
