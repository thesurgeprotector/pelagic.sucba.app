import SwiftUI
import PelagicKit

/// "Connect Dive Computer" from the + menu. Bluetooth download arrives in a
/// later version; until then this explains what's coming and points to
/// file import, which already works.
struct ConnectComputerView: View {
    let importInstead: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 56, weight: .light))
                        .foregroundStyle(.tint)
                        .padding(.top, 32)
                    Text("Bluetooth sync is coming")
                        .font(.title2.bold())
                    Text("Soon you'll download dives straight from your dive computer over Bluetooth, with no typing. Until then, export a file from your computer's app or another logbook and import it.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("UDDF, Subsurface and MacDive exports", systemImage: "doc")
                        Label("Garmin FIT files", systemImage: "applewatch")
                        Label("CSV spreadsheets", systemImage: "tablecells")
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Button(action: importInstead) {
                        Label("Import from File", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding(24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Dive Computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }
}

#Preview("Connect") {
    ConnectComputerView(importInstead: {})
}

#Preview("Connect, dark") {
    ConnectComputerView(importInstead: {}).preferredColorScheme(.dark)
}
