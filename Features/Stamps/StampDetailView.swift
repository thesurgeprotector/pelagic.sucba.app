import SwiftUI
import PelagicKit

/// A stamp's full design, big, with what earned it.
struct StampDetailView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let stamp: Stamp

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    StampArtwork(stamp: stamp, width: 260, locked: !stamp.isEarned)
                        .rotationEffect(.degrees(stamp.isEarned ? -4 : 0))
                        .padding(.top, 24)
                    VStack(spacing: 6) {
                        Text(StampText.title(stamp)).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                        Text(StampText.requirement(stamp.requirement, units: env.preferences.units))
                            .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if stamp.isEarned {
                        if let date = stamp.earnedOn {
                            Label(date.formatted(date: .long, time: .omitted), systemImage: "calendar")
                        } else {
                            Label("Stamped", systemImage: "checkmark.seal")
                        }
                    } else if let progress = stamp.progress {
                        VStack(spacing: 6) {
                            ProgressView(value: progress.fraction)
                            if let text = StampText.progress(stamp, units: env.preferences.units) {
                                Text(text).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 40)
                    } else {
                        Label("Not stamped yet", systemImage: "seal").foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview("Earned") {
    let stamp = StampBook.stamps(dives: SampleDives.all).first { $0.isEarned }!
    return StampDetailView(stamp: stamp).environment(AppEnvironment.preview())
}

#Preview("Locked, dark") {
    let stamp = StampBook.stamps(dives: SampleDives.all).first { !$0.isEarned && $0.progress != nil }!
    return StampDetailView(stamp: stamp).environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}
