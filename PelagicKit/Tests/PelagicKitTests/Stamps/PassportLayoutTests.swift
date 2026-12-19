import Foundation
import Testing
@testable import PelagicKit

/// The passport page layout: sizes by kind, a hand-stamped tilt that is the
/// same every time, and every stamp on its page.
struct PassportLayoutTests {
    static func stamps(_ count: Int, size: Stamp.Size = .small, shape: Stamp.Shape = .circle) -> [Stamp] {
        (0..<count).map { i in
            Stamp(id: "test.\(i)", title: "Stamp \(i)", requirement: .dives(i), category: .milestones, size: size, shape: shape,
                  symbol: "circle", isEarned: true, earnedOn: Date(timeIntervalSince1970: Double(i) * 86_400))
        }
    }

    @Test func sameStampsGiveTheSamePages() {
        let stamps = Self.stamps(20) + Self.stamps(3, size: .large, shape: .rectangle).map { var s = $0; s.id += ".cert"; return s }
        #expect(PassportLayout.pages(for: stamps) == PassportLayout.pages(for: stamps))
    }

    @Test func everyEarnedStampIsPlacedOnce() {
        var stamps = Self.stamps(30)
        stamps[3].isEarned = false
        let placed = PassportLayout.pages(for: stamps).flatMap(\.placements).map(\.stampID)
        #expect(placed.count == 29)
        #expect(Set(placed).count == 29)
        #expect(!placed.contains("test.3"))
    }

    @Test func stampsStayOnThePage() {
        let stamps = Self.stamps(15) + Self.stamps(6, size: .large, shape: .rectangle).map { var s = $0; s.id += ".big"; return s }
            + Self.stamps(8, size: .medium, shape: .oval).map { var s = $0; s.id += ".mid"; return s }
        for page in PassportLayout.pages(for: stamps) {
            for p in page.placements {
                #expect(p.x - p.width / 2 >= 0)
                #expect(p.x + p.width / 2 <= 1)
                #expect(p.y - p.height / 2 >= 0)
                #expect(p.y + p.height / 2 <= PassportLayout.pageAspect)
            }
        }
    }

    @Test func stampsDoNotPileUp() {
        let pages = PassportLayout.pages(for: Self.stamps(40))
        for page in pages {
            let ps = page.placements
            for i in ps.indices {
                for j in ps.indices where j > i {
                    let distance = hypot(ps[i].x - ps[j].x, ps[i].y - ps[j].y)
                    // Centres at least most of a stamp apart: neighbours may touch, never cover.
                    #expect(distance > 0.8 * min(ps[i].width, ps[j].width))
                }
            }
        }
    }

    @Test func certificationsAreBiggerThanSpecialtiesAndTheRest() {
        #expect(PassportLayout.width(for: .large) > PassportLayout.width(for: .medium))
        #expect(PassportLayout.width(for: .medium) > PassportLayout.width(for: .small))
    }

    @Test func stampsAreAskewButNotUpsideDown() {
        let tilts = PassportLayout.pages(for: Self.stamps(40)).flatMap(\.placements).map(\.rotationDegrees)
        #expect(tilts.allSatisfy { abs($0) <= PassportLayout.maxTiltDegrees })
        // Hand-stamped: not all level, and not all the same.
        #expect(tilts.contains { abs($0) > 1 })
        #expect(Set(tilts.map { ($0 * 10).rounded() }).count > 10)
    }

    @Test func seedIsStableAcrossLaunches() {
        // FNV-1a + SplitMix64: fixed values, the same on every platform.
        let seed = PassportLayout.Seed("dives.10")
        #expect(seed.unit(0) == PassportLayout.Seed("dives.10").unit(0))
        #expect(seed.unit(0) != seed.unit(1))
        #expect((-1...1).contains(seed.unit(0)))
    }

    @Test func manyStampsFlowOntoMorePages() {
        let pages = PassportLayout.pages(for: Self.stamps(60))
        #expect(pages.count > 1)
        #expect(pages.allSatisfy { !$0.placements.isEmpty })
    }

    static func stamp(_ id: String, _ category: Stamp.Category, size: Stamp.Size = .small, day: Double = 0) -> Stamp {
        Stamp(id: id, title: id, requirement: .dives(1), category: category, size: size, shape: .rectangle,
              symbol: "circle", isEarned: true, earnedOn: Date(timeIntervalSince1970: day * 86_400))
    }

    @Test func certificationPageComesFirstBigStampsFirst() {
        let stamps = [Self.stamp("dives.1", .milestones), Self.stamp("cert.special", .certifications, size: .medium),
                      Self.stamp("cert.core", .certifications, size: .large, day: 5), Self.stamp("country.MX", .countries)]
        let pages = PassportLayout.pages(for: stamps)
        // Short groups share a page, two at most (Serge, 2026-12-18).
        #expect(pages.map(\.sections) == [[.certifications, .milestones], [.countries]])
        #expect(pages[0].placements.map(\.stampID) == ["cert.core", "cert.special", "dives.1"])
        #expect(pages.allSatisfy { !$0.isContinued })
    }

    @Test func eachPageHoldsOneGroupAndEmptyGroupsHaveNoPage() {
        var stamps = Self.stamps(30)
        stamps += [Self.stamp("depth.18", .depth), Self.stamp("gas.nitrox", .gas)]
        var locked = Self.stamp("water.cold", .water)
        locked.isEarned = false
        stamps.append(locked)
        let pages = PassportLayout.pages(for: stamps)
        #expect(!pages.contains { $0.section == .water })
        #expect(pages.filter { $0.section == .milestones }.count > 1)
        #expect(pages.filter { $0.section == .milestones }.dropFirst().allSatisfy { $0.isContinued })
        let section = Dictionary(stamps.map { ($0.id, $0.category) }, uniquingKeysWith: { a, _ in a })
        for page in pages { #expect(page.placements.allSatisfy { section[$0.stampID].map(page.sections.contains) == true }) }
        // Depth and gas are short: they share a page; the long milestones don't.
        #expect(pages.contains { $0.sections == [.depth, .gas] })
        #expect(pages.filter { $0.section == .milestones }.allSatisfy { $0.secondSection == nil })
    }

    @Test func secondGroupSitsBelowItsHeader() throws {
        let stamps = [Self.stamp("depth.18", .depth), Self.stamp("gas.nitrox", .gas), Self.stamp("time.1h", .time)]
        let pages = PassportLayout.pages(for: stamps)
        #expect(pages.allSatisfy { $0.sections.count <= 2 })
        let shared = try #require(pages.first { $0.secondSection != nil })
        let headerY = try #require(shared.secondHeaderY)
        let first = shared.placements.filter { $0.stampID.hasPrefix(shared.section == .depth ? "depth" : "gas") }
        let second = shared.placements.filter { !first.contains($0) }
        #expect(first.allSatisfy { $0.y + $0.height / 2 <= headerY + 1e-9 })
        #expect(second.allSatisfy { $0.y - $0.height / 2 >= headerY + PassportLayout.subHeaderHeight - PassportLayout.maxNudge - 1e-9 })
    }

    @Test func stampsLeaveRoomForHeaderAndFooter() {
        for page in PassportLayout.pages(for: Self.stamps(40)) {
            for p in page.placements {
                #expect(p.y - p.height / 2 >= PassportLayout.headerHeight)
                #expect(p.y + p.height / 2 <= PassportLayout.pageAspect - PassportLayout.footerHeight + 0.02)
            }
        }
    }

    @Test func noStampsNoPages() {
        #expect(PassportLayout.pages(for: []).isEmpty)
    }
}

struct CountryOutlinesTests {
    @Test func bundledOutlinesCoverCommonDiveCountries() {
        let outlines = CountryOutlines.bundled
        for code in ["US", "MX", "EG", "PH", "ID", "AU", "TH", "BZ", "HN", "CR", "FJ", "BS"] {
            #expect(!outlines.rings(for: code).isEmpty, "missing \(code)")
        }
        #expect(outlines.rings(for: "mx") == outlines.rings(for: "MX"))
        #expect(outlines.rings(for: "ZZ").isEmpty)
    }

    @Test func pointsSitInTheUnitBox() {
        for (_, rings) in CountryOutlines.bundled.countries {
            for ring in rings {
                #expect(ring.count >= 3)
                #expect(ring.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
            }
        }
    }
}
