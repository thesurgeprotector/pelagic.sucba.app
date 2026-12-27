import Foundation
import Testing
@testable import PelagicKit

private let start = Date(timeIntervalSince1970: 1_780_000_000)
private func after(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
private let manila = TimeZone(identifier: "Asia/Manila")!

struct DiveTimerTests {
    @Test func aDayOfTwoDives() {
        var timer = DiveTimer()
        timer.startDive(at: start)
        #expect(timer.phase == .diving(since: start))
        timer.endDive(at: after(50), timeZone: manila)
        #expect(timer.phase == .surface(since: after(50)))
        timer.startDive(at: after(110))
        timer.endDive(at: after(155), timeZone: manila)
        timer.stop()
        #expect(timer.phase == .idle)
        #expect(timer.unlogged.map(\.durationSeconds) == [3000, 2700])
    }

    @Test func aSecondStartDoesNotRestartTheClock() {
        var timer = DiveTimer()
        timer.startDive(at: start)
        timer.startDive(at: after(5))
        #expect(timer.phase == .diving(since: start))
    }

    @Test func endingWithNoDiveDoesNothing() {
        var timer = DiveTimer()
        timer.endDive(at: start, timeZone: manila)
        #expect(timer == DiveTimer())
    }

    @Test func aMistakenEndCanBeTakenBack() {
        var timer = DiveTimer()
        timer.startDive(at: start)
        timer.endDive(at: after(10), timeZone: manila)
        #expect(timer.resumableDive != nil)
        timer.resumeDive()
        #expect(timer.phase == .diving(since: start))
        #expect(timer.unlogged.isEmpty)
    }

    @Test func aLoggedDiveCannotBeResumed() {
        var timer = DiveTimer()
        timer.startDive(at: start)
        timer.endDive(at: after(10), timeZone: manila)
        timer.remove(id: timer.unlogged[0].id)
        timer.resumeDive()
        #expect(timer.phase == .surface(since: after(10)))
    }

    @Test func stoppingMidDiveThrowsItAwayButKeepsEarlierDives() {
        var timer = DiveTimer()
        timer.startDive(at: start)
        timer.endDive(at: after(40), timeZone: manila)
        timer.startDive(at: after(100))
        timer.stop()
        #expect(timer.unlogged.count == 1)
        #expect(timer.phase == .idle)
    }

    @Test func aClockSetBackNeverGivesNegativeTime() {
        var timer = DiveTimer()
        timer.startDive(at: start)
        timer.endDive(at: after(-30), timeZone: manila)
        #expect(timer.unlogged[0].durationSeconds == 0)
    }

    @Test func theDraftHasTheTimesAndTheUsualDefaults() {
        let timed = DiveTimer.TimedDive(start: start, end: after(47), timeZoneIdentifier: "Asia/Manila")
        var defaults = LoggingDefaults()
        defaults.diveTypes = [.boat]
        let draft = DiveTimer.draft(for: timed, history: [], defaults: defaults)
        #expect(draft.id == timed.id)
        #expect(draft.startTime == start)
        #expect(draft.timeZoneIdentifier == "Asia/Manila")
        #expect(draft.details.durationSeconds == TimeInterval(47 * 60))
        #expect(draft.details.diveTypes == [.boat])
        #expect(draft.source == .manual)
    }
}

@MainActor
struct DiveTimerStoreTests {
    private final class Display: DiveTimerDisplay {
        var shown: [DiveTimer.Phase] = []
        func show(_ timer: DiveTimer) async { shown.append(timer.phase) }
    }

    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "timer-tests-\(UUID().uuidString)")!
    }

    @Test func keepsRunningAcrossALaunch() async {
        let defaults = freshDefaults()
        await DiveTimerStore(defaults: defaults).startDive(at: start)
        #expect(DiveTimerStore(defaults: defaults).timer.phase == .diving(since: start))
    }

    @Test func tellsTheDisplayOnlyWhenThePhaseChanges() async {
        let display = Display()
        let store = DiveTimerStore(defaults: freshDefaults(), display: display)
        await store.startDive(at: start)
        await store.startDive(at: after(1))
        await store.endDive(at: after(30), timeZone: manila)
        await store.remove(id: store.timer.unlogged[0].id)
        await store.stop()
        #expect(display.shown == [.diving(since: start), .surface(since: after(30)), .idle])
    }

    @Test func putsTheDisplayRightAfterALaunch() async {
        let defaults = freshDefaults()
        await DiveTimerStore(defaults: defaults).startDive(at: start)
        let display = Display()
        await DiveTimerStore(defaults: defaults, display: display).refreshDisplay()
        #expect(display.shown == [.diving(since: start)])
    }
}
