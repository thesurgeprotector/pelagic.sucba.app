import Foundation

/// Where each earned stamp lands in the passport logbook (Serge, 2026-12-15):
/// certifications biggest, specialties next, the rest smaller, and every
/// stamp a little off centre and askew, like stamps pressed by hand.
///
/// The jitter is seeded from the stamp's id, so a page looks the same every
/// time and on every device. Coordinates are in page units: x from 0 to 1
/// across the page, y from 0 to `pageAspect` down it.
public enum PassportLayout {
    public struct Placement: Sendable, Equatable, Hashable {
        public var stampID: String
        /// Centre of the stamp.
        public var x: Double
        public var y: Double
        /// Width of the stamp; its height is `width * shape.aspect`.
        public var width: Double
        public var height: Double
        /// Clockwise tilt in degrees.
        public var rotationDegrees: Double
    }

    public struct Page: Sendable, Equatable, Hashable {
        /// The group this page holds (the first, when it holds two).
        public var section: Stamp.Category
        /// True on the second and later pages of a group.
        public var isContinued: Bool
        /// Every stamp on the page, both groups'.
        public var placements: [Placement]
        /// A second short group sharing the page (Serge, 2026-12-18: up to
        /// two groups on a page to save room), headed at `secondHeaderY`.
        public var secondSection: Stamp.Category?
        public var secondHeaderY: Double?

        public init(section: Stamp.Category, isContinued: Bool, placements: [Placement], secondSection: Stamp.Category? = nil, secondHeaderY: Double? = nil) {
            self.section = section
            self.isContinued = isContinued
            self.placements = placements
            self.secondSection = secondSection
            self.secondHeaderY = secondHeaderY
        }

        /// The groups on the page, in order.
        public var sections: [Stamp.Category] { [section] + (secondSection.map { [$0] } ?? []) }
    }

    /// Height over width of a passport page.
    public static let pageAspect = 1.42
    static let margin = 0.05
    static let gap = 0.04
    /// Room at the top of each page for the group's header.
    public static let headerHeight = 0.13
    /// Room at the bottom for the punched app name and the diver's name.
    public static let footerHeight = 0.24
    /// Room for the second group's smaller header, mid-page.
    public static let subHeaderHeight = 0.08
    public static let maxTiltDegrees = 9.0
    static let maxNudge = 0.018

    /// Stamp width in page units.
    public static func width(for size: Stamp.Size) -> Double {
        switch size {
        case .large: 0.48
        case .medium: 0.36
        case .small: 0.26
        }
    }

    /// Groups in passport order: certification stamps first (Serge,
    /// 2026-12-15), then the rest in the Stamps screen's order.
    public static let sectionOrder: [Stamp.Category] =
        [.certifications] + Stamp.Category.allCases.filter { $0 != .certifications }

    /// Lays out earned stamps, a group per page (a group that overflows
    /// takes more pages), except that a group that fits on one page shares
    /// it with the next group when that one fits in the room left. Never
    /// more than two groups on a page. Groups with no earned stamp get no page.
    /// Certifications go biggest first; otherwise the order given is kept
    /// (pass `StampBook` order: oldest first).
    public static func pages(for stamps: [Stamp]) -> [Page] {
        let earned = stamps.filter(\.isEarned)
        let groups: [(section: Stamp.Category, stamps: [Stamp])] = sectionOrder.compactMap { section in
            var group = earned.filter { $0.category == section }
            guard !group.isEmpty else { return nil }
            if section == .certifications {
                // Stable: biggest first, earlier ones first within a size.
                group = group.enumerated().sorted { a, b in
                    a.element.size != b.element.size ? a.element.size > b.element.size : a.offset < b.offset
                }.map(\.element)
            }
            return (section, group)
        }
        var pages: [Page] = []
        var index = 0
        while index < groups.count {
            let (section, group) = groups[index]
            let laid = layOut(group)
            for (n, placements) in laid.enumerated() {
                pages.append(Page(section: section, isContinued: n > 0, placements: placements))
            }
            index += 1
            // A one-page group takes the next group on the same page if it fits.
            guard laid.count == 1, index < groups.count, let last = pages.last else { continue }
            let used = last.placements.map { $0.y + $0.height / 2 }.max() ?? (margin + headerHeight)
            let headerY = used + gap
            let next = layOut(groups[index].stamps, top: headerY + subHeaderHeight)
            if next.count == 1, next[0].count == groups[index].stamps.count {
                pages[pages.count - 1] = Page(section: section, isContinued: false, placements: last.placements + next[0],
                                              secondSection: groups[index].section, secondHeaderY: headerY)
                index += 1
            }
        }
        return pages
    }

    /// Shelf rows, left to right and top to bottom, between the header and
    /// the footer; a new page when the next row doesn't fit.
    static func layOut(_ stamps: [Stamp], top firstTop: Double? = nil) -> [[Placement]] {
        let top = margin + headerHeight
        let bottom = pageAspect - footerHeight
        var pages: [[Placement]] = []
        var current: [Placement] = []
        var row: [(stamp: Stamp, width: Double, height: Double)] = []
        var y = firstTop ?? top

        func flushRow() {
            guard !row.isEmpty else { return }
            let rowHeight = row.map(\.height).max() ?? 0
            let used = row.map(\.width).reduce(0, +)
            // Spread the slack between the stamps so rows don't hug the left edge.
            let spare = max(0, 1 - 2 * margin - used)
            let spacing = spare / Double(row.count + 1)
            var x = margin + spacing
            for item in row {
                let seed = Seed(item.stamp.id)
                let nudgeX = seed.unit(0) * maxNudge
                let nudgeY = seed.unit(1) * maxNudge
                let tilt = seed.unit(2) * maxTiltDegrees
                // Smaller stamps float within the row's height.
                let float = (rowHeight - item.height) * (seed.unit(3) + 1) / 2
                current.append(Placement(stampID: item.stamp.id,
                                         x: x + item.width / 2 + nudgeX,
                                         y: y + float + item.height / 2 + nudgeY,
                                         width: item.width, height: item.height, rotationDegrees: tilt))
                x += item.width + spacing
            }
            y += rowHeight + gap
            row = []
        }

        for stamp in stamps {
            let w = width(for: stamp.size)
            let h = w * stamp.shape.aspect
            // The row with this stamp added, gaps between stamps included.
            let rowWidth = row.map(\.width).reduce(0, +) + w + Double(row.count) * gap
            if !row.isEmpty, rowWidth > 1 - 2 * margin + 1e-9 {
                flushRow()
            }
            let rowHeight = max(row.map(\.height).max() ?? 0, h)
            if y + rowHeight > bottom, !(current.isEmpty && row.isEmpty) {
                // Finish this page with what fits, then start a new one.
                if !row.isEmpty, y + (row.map(\.height).max() ?? 0) <= bottom { flushRow() }
                if !current.isEmpty { pages.append(current) }
                current = []
                y = top
            }
            row.append((stamp, w, h))
        }
        flushRow()
        if !current.isEmpty { pages.append(current) }
        return pages
    }

    /// A stable pseudo-random source from a string (FNV-1a, then SplitMix64),
    /// the same on every platform, unlike Swift's per-launch `hashValue`.
    public struct Seed: Sendable {
        let base: UInt64

        public init(_ text: String) {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            base = hash
        }

        /// A value in -1...1 for the n-th draw.
        public func unit(_ n: UInt64) -> Double {
            var z = base &+ (n &+ 1) &* 0x9e37_79b9_7f4a_7c15
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53) * 2 - 1
        }
    }
}
