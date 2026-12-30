import Foundation
import Testing
@testable import PelagicKit

struct NewDiveDefaultsTests {
    private let zone = TimeZone(identifier: "UTC")!

    @Test func blankDefaultsLeaveANewDiveAsBefore() {
        let dive = DiveAutofill.newDive(startTime: .now, timeZone: zone, history: [])
        #expect(dive.details.diveTypes.isEmpty)
        #expect(dive.details.safetyStop == nil)
        #expect(dive.gas.tanks.isEmpty)
        #expect(dive.environment.water == .salt)
    }

    @Test func defaultsFillANewDive() {
        let defaults = LoggingDefaults(diveTypes: [.boat, .reef], water: .fresh, gas: .nitrox(32), tankPresetID: "al80", logsSafetyStop: true)
        let dive = DiveAutofill.newDive(startTime: .now, timeZone: zone, history: [], defaults: defaults, units: .imperial)
        #expect(dive.details.diveTypes == [.boat, .reef])
        #expect(dive.environment.water == .fresh)
        #expect(dive.gas.primary?.mix == .nitrox(32))
        #expect(dive.gas.primary?.tank.presetID == "al80")
        #expect(dive.details.safetyStop == SafetyStop.standard(for: .imperial))
    }

    @Test func ownSafetyStopAndGasWithoutTank() {
        let stop = SafetyStop(depthMeters: 6, durationSeconds: 240)
        let defaults = LoggingDefaults(gas: .air, logsSafetyStop: true, safetyStop: stop)
        let dive = DiveAutofill.newDive(startTime: .now, timeZone: zone, history: [], defaults: defaults)
        #expect(dive.details.safetyStop == stop)
        #expect(dive.gas.tanks.count == 1)
        #expect(dive.gas.primary?.mix == .air)
        #expect(defaults.safetyStop(for: .metric) == stop)
        #expect(LoggingDefaults().safetyStop(for: .metric) == SafetyStop.standard(for: .metric))
    }

    @Test func defaultWaterBeatsMostUsed() {
        var lake = SampleDives.morningReef
        lake.environment.water = .fresh
        let dive = DiveAutofill.newDive(startTime: .now, timeZone: zone, history: [lake], defaults: LoggingDefaults(water: .brackish))
        #expect(dive.environment.water == .brackish)
    }

    @Test func defaultsRoundTripAndToleratePartialData() throws {
        let defaults = LoggingDefaults(diveTypes: [.shore], water: .salt, gas: .nitrox(36), tankPresetID: "hp100", logsSafetyStop: true, safetyStop: SafetyStop(depthMeters: 5, durationSeconds: 180))
        #expect(try JSONDecoder().decode(LoggingDefaults.self, from: JSONEncoder().encode(defaults)) == defaults)
        let partial = try JSONDecoder().decode(LoggingDefaults.self, from: Data(#"{"diveTypes":["boat"],"water":"lava"}"#.utf8))
        #expect(partial == LoggingDefaults(diveTypes: [.boat]))
    }

    @Test func firstWeekday() {
        #expect(FirstWeekday.monday.calendar(adjusting: Calendar(identifier: .gregorian)).firstWeekday == 2)
        #expect(FirstWeekday.sunday.calendarValue == 1)
        #expect(FirstWeekday.saturday.calendarValue == 7)
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        #expect(FirstWeekday.system.calendar(adjusting: calendar).firstWeekday == 2)
    }

    @MainActor
    @Test func storePersistsDefaultsAppearanceAndWeekday() {
        let defaults = UserDefaults(suiteName: "NewDiveDefaultsTests.\(UUID().uuidString)")!
        let store = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(store.appearance == .system)
        #expect(store.firstWeekday == .system)
        #expect(store.logging == LoggingDefaults())
        store.appearance = .dark
        store.firstWeekday = .monday
        store.logging = LoggingDefaults(diveTypes: [.boat], gas: .nitrox(32))
        let reopened = PreferencesStore(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(reopened.appearance == .dark)
        #expect(reopened.firstWeekday == .monday)
        #expect(reopened.logging == LoggingDefaults(diveTypes: [.boat], gas: .nitrox(32)))
    }
}

struct PastPeopleTests {
    private func dive(_ day: Int, buddies: [String] = [], guide: String = "", center: String? = nil, agency: TrainingAgency? = nil, number: String? = nil) -> DiveLog {
        var dive = DiveLog(startTime: Date(timeIntervalSince1970: TimeInterval(day) * 86_400))
        dive.people = DivePeople(buddies: buddies, guide: guide, guideCenter: center, guideAgency: agency, guideNumber: number)
        return dive
    }

    @Test func buddiesMostUsedFirstWithoutDuplicates() {
        let past = PastPeople(dives: [
            dive(1, buddies: ["Jo (sample)", "Alex (sample)"]),
            dive(2, buddies: ["alex (sample)"]),
            dive(3, buddies: ["Sam (sample)", " "]),
        ])
        #expect(past.buddies == ["alex (sample)", "Sam (sample)", "Jo (sample)"])
    }

    @Test func guidesKeepTheirLatestDetails() {
        let past = PastPeople(dives: [
            dive(1, guide: "Kai (sample)", center: "Old Shop (placeholder)", agency: .ssi, number: "111"),
            dive(2, guide: "Kai (sample)", center: "New Shop (placeholder)"),
        ])
        #expect(past.guides.count == 1)
        #expect(past.guides[0] == PastGuide(name: "Kai (sample)", center: "New Shop (placeholder)", agency: .ssi, number: "111"))
        #expect(PastPeople(dives: [dive(1)]).guides.isEmpty)
    }

    @Test func pickingAPastGuideFillsTheirDetails() {
        let past = PastPeople(dives: [dive(1, guide: "Kai (sample)", center: "Shop (placeholder)", agency: .padi, number: "12345")])
        var people = DivePeople()
        people.setGuide("kai (sample)", from: past)
        #expect(people.guideCenter == "Shop (placeholder)")
        #expect(people.guideAgency == .padi)
        #expect(people.guideNumber == "12345")

        // A different guide clears the old details.
        people.setGuide("Someone New (sample)", from: past)
        #expect(people.guideCenter == nil && people.guideAgency == nil && people.guideNumber == nil)

        // Typing the same name again keeps what was entered.
        people.guideNumber = "999"
        people.setGuide("Someone New (sample)", from: past)
        #expect(people.guideNumber == "999")
    }

    @Test func pickingAPastGuideFillsTheirRoleButNotACertification() {
        var taught = DivePeople(guide: "Kai (sample)", guideRole: .instructor, certificationID: UUID())
        taught.guideNumber = "1"
        var earlier = DiveLog(startTime: Date(timeIntervalSince1970: 86_400))
        earlier.people = taught
        var people = DivePeople()
        people.setGuide("Kai (sample)", from: PastPeople(dives: [earlier]))
        #expect(people.guideRole == .instructor)
        #expect(people.certificationID == nil)
    }

    @Test func certificationLinksOnlyForInstructors() {
        let card = Certification(course: TrainingCourse(agency: .padi, name: "Open Water Diver"))
        var people = DivePeople(guide: "Kai (sample)", guideRole: .instructor, certificationID: card.id)
        #expect(people.certification(in: [card]) == card)
        #expect(people.certification(in: []) == nil)
        people.guideRole = .guide
        #expect(people.certification(in: [card]) == nil)
    }

    @Test func olderPeoplePayloadDecodes() throws {
        let people = try JSONDecoder().decode(DivePeople.self, from: Data(#"{"buddies":["A"],"guide":"B"}"#.utf8))
        #expect(people == DivePeople(buddies: ["A"], guide: "B"))
    }
}

struct TrainingTests {
    @Test func catalogsStartWithTheCoreProgression() {
        #expect(CourseCatalog.groups(for: .padi).first?.title == "Core courses")
        let padi = CourseCatalog.courses(for: .padi)
        #expect(padi.firstIndex(of: "Open Water Diver")! < padi.firstIndex(of: "Advanced Open Water Diver")!)
        #expect(padi.firstIndex(of: "Rescue Diver")! < padi.firstIndex(of: "Deep Diver")!)
        #expect(CourseCatalog.courses(for: .ssi).contains("Advanced Adventurer"))
        #expect(CourseCatalog.courses(for: .gue).contains("GUE Fundamentals"))
        #expect(CourseCatalog.courses(for: .other).isEmpty)
        for agency in TrainingAgency.allCases {
            let courses = CourseCatalog.courses(for: agency)
            #expect(Set(courses).count == courses.count, "duplicate course in \(agency)")
        }
    }

    @Test func displayNames() {
        #expect(TrainingCourse(agency: .padi, name: "Deep Diver").displayName == "PADI Deep Diver")
        #expect(TrainingCourse(agency: .other, agencyName: "NAUI", name: "Master Scuba Diver").displayName == "NAUI Master Scuba Diver")
        #expect(TrainingCourse(agency: .other, name: "Club course").displayName == "Club course")
    }

    @Test func courseRoundTripsAndUnknownAgencyReadsAsOther() throws {
        var details = DiveDetails(diveTypes: [.training])
        details.course = TrainingCourse(agency: .gue, name: "Recreational Diver 1")
        #expect(try JSONDecoder().decode(DiveDetails.self, from: JSONEncoder().encode(details)) == details)
        let unknown = try JSONDecoder().decode(TrainingCourse.self, from: Data(#"{"agency":"cmas","name":"One Star"}"#.utf8))
        #expect(unknown.agency == .other)
        // Older dives have no course.
        let old = try JSONDecoder().decode(DiveDetails.self, from: Data(#"{"diveTypes":[],"decoStops":[]}"#.utf8))
        #expect(old.course == nil)
    }
}
