import Foundation

/// A dive site outline being drawn or adjusted: one or more shapes, each a
/// ring of corner points. Rings are kept open here (the last point does not
/// repeat the first); `closedRings` is the stored form (`RegistrySite.outline`).
public struct OutlineShape: Sendable, Equatable {
    /// One corner of one shape.
    public struct PointID: Hashable, Sendable {
        public var ring: Int
        public var index: Int
        public init(ring: Int, index: Int) {
            self.ring = ring
            self.index = index
        }
    }

    public enum Problem: Sendable, Equatable {
        /// Fewer than three different corners.
        case tooFewPoints
        /// The line crosses over itself, like a figure 8.
        case crossesItself
    }

    /// Stored coordinates keep 5 decimals (about 1 m).
    public static let decimals = 5

    public private(set) var rings: [[Coordinate]]

    /// - Parameter outline: rings as stored; a repeated last point is dropped.
    public init(_ outline: [[Coordinate]]? = nil) {
        rings = (outline ?? []).map(Self.opened).filter { !$0.isEmpty }
    }

    public var isEmpty: Bool { rings.isEmpty }
    public var pointCount: Int { rings.reduce(0) { $0 + $1.count } }

    /// The stored form: rounded, each ring ending on its first point.
    public var closedRings: [[Coordinate]] {
        rings.map { ring in
            var out: [Coordinate] = []
            for point in ring.map(Self.rounded) where point != out.last { out.append(point) }
            if out.count > 1, out.first == out.last { out.removeLast() }
            return out + out.prefix(1)
        }
    }

    /// The same outline once stored, whatever the rounding of the source.
    public func matches(_ other: OutlineShape) -> Bool { closedRings == other.closedRings }

    public subscript(point: PointID) -> Coordinate? {
        guard rings.indices.contains(point.ring), rings[point.ring].indices.contains(point.index) else { return nil }
        return rings[point.ring][point.index]
    }

    // MARK: Editing

    public mutating func move(_ point: PointID, to coordinate: Coordinate) {
        guard self[point] != nil else { return }
        rings[point.ring][point.index] = coordinate
    }

    /// Adds a corner on the line that leaves `point`.
    /// - Returns: the new corner.
    @discardableResult
    public mutating func insert(_ coordinate: Coordinate, after point: PointID) -> PointID? {
        guard self[point] != nil else { return nil }
        rings[point.ring].insert(coordinate, at: point.index + 1)
        return PointID(ring: point.ring, index: point.index + 1)
    }

    /// Removes a corner. A shape down to its last three goes away whole.
    public mutating func remove(_ point: PointID) {
        guard self[point] != nil else { return }
        if rings[point.ring].count <= 3 { rings.remove(at: point.ring) } else { rings[point.ring].remove(at: point.index) }
    }

    public mutating func removeRing(_ ring: Int) {
        guard rings.indices.contains(ring) else { return }
        rings.remove(at: ring)
    }

    /// Adds a finished shape.
    /// - Parameter keepingOthers: false replaces the whole outline with it.
    public mutating func add(_ ring: [Coordinate], keepingOthers: Bool) {
        let ring = Self.opened(ring)
        guard Self.canClose(ring) else { return }
        rings = keepingOthers ? rings + [ring] : [ring]
    }

    // MARK: Checks

    /// At least three different corners, once stored.
    public static func canClose(_ corners: [Coordinate]) -> Bool { Set(corners.map(rounded)).count >= 3 }

    public var problems: [Problem] {
        var found: [Problem] = []
        if !rings.allSatisfy(Self.canClose) { found.append(.tooFewPoints) }
        if rings.contains(where: Self.crossesItself) { found.append(.crossesItself) }
        return found
    }

    static func crossesItself(_ ring: [Coordinate]) -> Bool {
        guard ring.count > 3 else { return false }
        let points = plane(ring + ring.prefix(1))
        for i in 0..<(points.count - 1) {
            for j in (i + 1)..<(points.count - 1) where crossing(points[i], points[i + 1], points[j], points[j + 1]) != nil { return true }
        }
        return false
    }

    // MARK: Freehand

    /// Turns a line drawn by hand into a shape: loose ends that overshoot
    /// the start are cut off, and points that barely bend the line go.
    /// - Returns: nil when the line is too small to enclose anything.
    public static func ring(fromStroke stroke: [Coordinate], toleranceMeters: Double) -> [Coordinate]? {
        let loop = trimmingLooseEnds(stroke)
        guard loop.count >= 3 else { return nil }
        // Split at the point farthest from the start, so both halves have
        // two real ends to simplify between.
        let flat = plane(loop)
        let far = flat.indices.max { hypot(flat[$0].x, flat[$0].y) < hypot(flat[$1].x, flat[$1].y) } ?? 0
        guard far > 0, hypot(flat[far].x, flat[far].y) > toleranceMeters else { return nil }
        let there = simplified(Array(loop[0...far]), toleranceMeters: toleranceMeters)
        let back = simplified(Array(loop[far...]) + [loop[0]], toleranceMeters: toleranceMeters)
        let ring = opened(there + back.dropFirst())
        return ring.count >= 3 ? ring : nil
    }

    /// A hand rarely ends exactly where it began. When the line crosses
    /// itself, the closed loop is the shape and the tails are dropped, as
    /// long as the loop is most of the line.
    static func trimmingLooseEnds(_ stroke: [Coordinate]) -> [Coordinate] {
        guard stroke.count > 3, let origin = stroke.first else { return stroke }
        let points = plane(stroke)
        var best: (from: Int, to: Int, at: (x: Double, y: Double))?
        for i in 0..<(points.count - 1) {
            for j in stride(from: points.count - 2, to: i + 1, by: -1) {
                if let best, j - i <= best.to - best.from { break }
                if let at = crossing(points[i], points[i + 1], points[j], points[j + 1]) { best = (i, j, at) }
            }
        }
        guard let best, (best.to - best.from) * 2 >= points.count else { return stroke }
        return [coordinate(best.at, from: origin)] + stroke[(best.from + 1)...best.to]
    }

    /// Ramer–Douglas–Peucker: keeps both ends and every point that is more
    /// than the tolerance off the straight line.
    static func simplified(_ line: [Coordinate], toleranceMeters: Double) -> [Coordinate] {
        guard line.count > 2 else { return line }
        let points = plane(line)
        var keep = Set([0, line.count - 1])
        var spans = [(0, line.count - 1)]
        while let (start, end) = spans.popLast() {
            guard end - start > 1 else { continue }
            var worst = (index: start, distance: 0.0)
            for i in (start + 1)..<end {
                let d = distance(points[i], toSegment: points[start], points[end])
                if d > worst.distance { worst = (i, d) }
            }
            guard worst.distance > toleranceMeters else { continue }
            keep.insert(worst.index)
            spans += [(start, worst.index), (worst.index, end)]
        }
        return keep.sorted().map { line[$0] }
    }

    // MARK: Geometry

    static func rounded(_ c: Coordinate) -> Coordinate {
        let scale = pow(10, Double(decimals))
        return Coordinate(latitude: (c.latitude * scale).rounded() / scale, longitude: (c.longitude * scale).rounded() / scale)
    }

    private static func opened(_ ring: [Coordinate]) -> [Coordinate] {
        ring.count > 1 && ring.first == ring.last ? Array(ring.dropLast()) : ring
    }

    private static let metersPerDegree = 111_195.0

    /// Meters east and north of the first point: flat, which is close enough
    /// for shapes the size of a dive site. Safe across the 180° line.
    private static func plane(_ line: [Coordinate]) -> [(x: Double, y: Double)] {
        guard let origin = line.first else { return [] }
        let shrink = cos(origin.latitude * .pi / 180)
        return line.map { c in
            (remainder(c.longitude - origin.longitude, 360) * metersPerDegree * shrink, (c.latitude - origin.latitude) * metersPerDegree)
        }
    }

    private static func coordinate(_ p: (x: Double, y: Double), from origin: Coordinate) -> Coordinate {
        let shrink = max(0.01, cos(origin.latitude * .pi / 180))
        return Coordinate(latitude: origin.latitude + p.y / metersPerDegree,
                          longitude: remainder(origin.longitude + p.x / (metersPerDegree * shrink), 360))
    }

    /// Where two segments cross, not counting ends that only touch: outlines
    /// with an island cut out run along the same slit twice.
    private static func crossing(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), _ c: (x: Double, y: Double), _ d: (x: Double, y: Double)) -> (x: Double, y: Double)? {
        let r = (x: b.x - a.x, y: b.y - a.y), s = (x: d.x - c.x, y: d.y - c.y)
        let cross = r.x * s.y - r.y * s.x
        guard cross != 0 else { return nil }
        let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / cross
        let u = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / cross
        let edge = 1e-9
        guard t > edge, t < 1 - edge, u > edge, u < 1 - edge else { return nil }
        return (a.x + t * r.x, a.y + t * r.y)
    }

    private static func distance(_ p: (x: Double, y: Double), toSegment a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
}

/// One outline open for editing, with undo and redo.
public struct OutlineEdit: Sendable, Equatable {
    public let original: OutlineShape
    public private(set) var shape: OutlineShape
    private var undone: [OutlineShape] = []
    private var done: [OutlineShape] = []

    /// - Parameters:
    ///   - original: what the app shows now.
    ///   - shape: where to start from, when an earlier edit was saved.
    public init(original: OutlineShape, shape: OutlineShape? = nil) {
        self.original = original
        self.shape = shape ?? original
    }

    public var isChanged: Bool { !shape.matches(original) }
    public var canUndo: Bool { !done.isEmpty }
    public var canRedo: Bool { !undone.isEmpty }

    /// Makes one change that undo takes back in one go.
    public mutating func change(_ edit: (inout OutlineShape) -> Void) {
        var next = shape
        edit(&next)
        guard next != shape else { return }
        begin()
        shape = next
    }

    /// Starts a drag: every `adjust` until the next `begin` or `change` is
    /// one step to undo.
    public mutating func begin() {
        done.append(shape)
        undone = []
    }

    /// Moves things along during a drag, without a step of its own.
    public mutating func adjust(_ edit: (inout OutlineShape) -> Void) { edit(&shape) }

    public mutating func undo() {
        guard let last = done.popLast() else { return }
        undone.append(shape)
        shape = last
    }

    public mutating func redo() {
        guard let next = undone.popLast() else { return }
        done.append(shape)
        shape = next
    }
}
