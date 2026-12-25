import ActivityKit
import SwiftUI
import PelagicKit

/// The dive timer: dive time, then surface interval, and the timed dives
/// waiting to be logged. Free for everyone.
struct DiveTimerView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var logging: DiveLog?
    @State private var confirmingDiscard = false
    @State private var saveError: String?

    private var store: DiveTimerStore { env.timer }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    clock
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if !ActivityAuthorizationInfo().areActivitiesEnabled {
                            Text("To see the timer on your Lock Screen, turn on Live Activities for \(Brand.appName) in the Settings app.")
                        }
                        Text("For your log only. Always dive with your dive computer.")
                    }
                }
                if !store.timer.unlogged.isEmpty {
                    Section("Ready to log") {
                        ForEach(store.timer.unlogged.reversed()) { dive in
                            TimedDiveRow(dive: dive) { log(dive) }
                                .swipeActions {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        Task { await store.remove(id: dive.id) }
                                    }
                                }
                        }
                    }
                }
                if let saveError {
                    Section { Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Dive Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .sheet(item: $logging) { draft in
            LogDiveView(dive: draft, mode: .new, onSave: save)
        }
    }

    @ViewBuilder
    private var clock: some View {
        VStack(spacing: 16) {
            switch store.timer.phase {
            case .idle:
                Image(systemName: "stopwatch").font(.system(size: 48, weight: .light)).foregroundStyle(.tint)
                Text("Time a dive from the surface. It shows on the Lock Screen and becomes a dive to log when it ends.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                startButton
            case .diving(let since):
                RunningClock(title: "Dive time", since: since)
                Button { Task { await store.endDive() } } label: {
                    Text("End Dive").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button("Discard", role: .destructive) { confirmingDiscard = true }
                    .buttonStyle(.borderless)
                    .confirmationDialog("Discard this dive?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                        Button("Discard Dive", role: .destructive) { Task { await store.stop() } }
                    } message: {
                        Text("The time so far won't be kept.")
                    }
            case .surface(let since):
                RunningClock(title: "Surface interval", since: since)
                startButton
                HStack(spacing: 24) {
                    if store.timer.resumableDive != nil {
                        Button("Resume Dive") { Task { await store.resumeDive() } }
                    }
                    Button("Stop") { Task { await store.stop() } }
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var startButton: some View {
        Button { Task { await store.startDive() } } label: {
            Text("Start Dive").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func log(_ timed: DiveTimer.TimedDive) {
        let history = (try? env.dives.allDives()) ?? []
        let draft = DiveTimer.draft(for: timed, history: history, defaults: env.preferences.logging, units: env.preferences.units)
        logging = GearDefaults.applying(GearDefaults.startingGear(on: draft.startTime, history: history, settings: env.preferences.gear, locker: try? env.dives.lockerItems()), to: draft)
    }

    private func save(_ dive: DiveLog) {
        do {
            try env.dives.save(dive)
            saveError = nil
            Task { await store.remove(id: dive.id) }
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct RunningClock: View {
    let title: LocalizedStringKey
    let since: Date

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(since, style: .timer)
                .font(.system(size: 56, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

private struct TimedDiveRow: View {
    @Environment(\.dateTimePreferences) private var dateTime
    let dive: DiveTimer.TimedDive
    let log: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Formatting.duration(dive.durationSeconds)).font(.headline)
                Text(dateTime.dateAndTime(dive.start, timeZone: TimeZone(identifier: dive.timeZoneIdentifier) ?? .current))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Log Dive", action: log).buttonStyle(.bordered)
        }
    }
}

private let timedSample = DiveTimer.TimedDive(start: .now.addingTimeInterval(-6_000), end: .now.addingTimeInterval(-3_000), timeZoneIdentifier: "Asia/Manila")

#Preview("Not running") {
    DiveTimerView().environment(AppEnvironment.preview())
}

#Preview("Diving") {
    DiveTimerView().environment(AppEnvironment.preview(timer: DiveTimer(phase: .diving(since: .now.addingTimeInterval(-1_500)))))
}

#Preview("Surface, dark") {
    DiveTimerView()
        .environment(AppEnvironment.preview(timer: DiveTimer(phase: .surface(since: timedSample.end), unlogged: [timedSample])))
        .preferredColorScheme(.dark)
}
