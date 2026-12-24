import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import PelagicKit

/// The dive timer on the Lock Screen and in the Dynamic Island.
struct DiveTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DiveTimerAttributes.self) { context in
            LockScreenTimer(phase: context.state)
                .activityBackgroundTint(Color(red: 0.02, green: 0.13, blue: 0.29))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(AppLink.diveTimer.url)
        } dynamicIsland: { context in
            let phase = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(phase.title, systemImage: phase.symbol).font(.subheadline.weight(.medium)).foregroundStyle(phase.tint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(phase: phase).font(.title2.weight(.semibold).monospacedDigit()).frame(maxWidth: 110)
                }
                DynamicIslandExpandedRegion(.bottom) { TimerButtons(phase: phase) }
            } compactLeading: {
                Image(systemName: phase.symbol).foregroundStyle(phase.tint)
            } compactTrailing: {
                TimerText(phase: phase).monospacedDigit().frame(maxWidth: 56).foregroundStyle(phase.tint)
            } minimal: {
                Image(systemName: phase.symbol).foregroundStyle(phase.tint)
            }
            .widgetURL(AppLink.diveTimer.url)
        }
    }
}

private extension DiveTimer.Phase {
    var since: Date? {
        switch self {
        case .idle: nil
        case .diving(let since), .surface(let since): since
        }
    }

    var title: String {
        switch self {
        case .idle: ""
        case .diving: String(localized: "Dive time")
        case .surface: String(localized: "Surface interval")
        }
    }

    var symbol: String {
        if case .diving = self { "water.waves.and.arrow.down" } else { "sun.max.fill" }
    }

    var tint: Color {
        if case .diving = self { .cyan } else { .yellow }
    }
}

private struct TimerText: View {
    let phase: DiveTimer.Phase

    var body: some View {
        if let since = phase.since {
            Text(since, style: .timer).multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

private struct LockScreenTimer: View {
    let phase: DiveTimer.Phase

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label(phase.title, systemImage: phase.symbol)
                    .font(.headline)
                    .foregroundStyle(phase.tint)
                Spacer()
                TimerText(phase: phase)
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            TimerButtons(phase: phase)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private struct TimerButtons: View {
    let phase: DiveTimer.Phase

    var body: some View {
        HStack(spacing: 10) {
            if case .diving = phase {
                Button(intent: EndDiveTimerIntent()) { Text("End Dive").frame(maxWidth: .infinity) }.tint(.cyan)
            } else {
                Button(intent: StartDiveTimerIntent()) { Text("Start Dive").frame(maxWidth: .infinity) }.tint(.cyan)
                Button(intent: StopDiveTimerIntent()) { Text("Stop").frame(maxWidth: .infinity) }.tint(.gray)
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.bordered)
    }
}

#Preview("Lock Screen", as: .content, using: DiveTimerAttributes()) {
    DiveTimerLiveActivity()
} contentStates: {
    DiveTimer.Phase.diving(since: .now.addingTimeInterval(-1_500))
    DiveTimer.Phase.surface(since: .now.addingTimeInterval(-4_000))
}

#Preview("Dynamic Island", as: .dynamicIsland(.expanded), using: DiveTimerAttributes()) {
    DiveTimerLiveActivity()
} contentStates: {
    DiveTimer.Phase.diving(since: .now.addingTimeInterval(-1_500))
    DiveTimer.Phase.surface(since: .now.addingTimeInterval(-4_000))
}
