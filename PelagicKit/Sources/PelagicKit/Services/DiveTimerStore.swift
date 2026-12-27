import Foundation
import Observation

/// Shows the running timer outside the app (Lock Screen, Dynamic Island).
@MainActor
public protocol DiveTimerDisplay: AnyObject {
    func show(_ timer: DiveTimer) async
}

/// Keeps the dive timer across launches and in step with its display. Every
/// button, wherever it is drawn, goes through here.
@MainActor
@Observable
public final class DiveTimerStore {
    public private(set) var timer: DiveTimer

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let display: (any DiveTimerDisplay)?
    private static let key = "dive.timer"

    /// `timer` starts from a given state instead of the saved one.
    public init(timer: DiveTimer? = nil, defaults: UserDefaults = .standard, display: (any DiveTimerDisplay)? = nil) {
        self.defaults = defaults
        self.display = display
        self.timer = timer ?? defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(DiveTimer.self, from: $0) } ?? DiveTimer()
    }

    public func startDive(at date: Date = .now) async { await change { $0.startDive(at: date) } }

    public func endDive(at date: Date = .now, timeZone: TimeZone = .current) async {
        await change { $0.endDive(at: date, timeZone: timeZone) }
    }

    public func resumeDive() async { await change { $0.resumeDive() } }
    public func stop() async { await change { $0.stop() } }
    public func remove(id: UUID) async { await change { $0.remove(id: id) } }

    /// Puts the display right after a launch, e.g. when the phone restarted
    /// mid-dive and the Lock Screen timer went with it.
    public func refreshDisplay() async { await display?.show(timer) }

    private func change(_ edit: (inout DiveTimer) -> Void) async {
        var next = timer
        edit(&next)
        guard next != timer else { return }
        let phaseChanged = next.phase != timer.phase
        timer = next
        // Saved before the display is touched: the system can end the app
        // right after a Lock Screen button.
        defaults.set(try? JSONEncoder().encode(next), forKey: Self.key)
        if phaseChanged { await display?.show(next) }
    }
}
