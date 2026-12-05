import SwiftUI
import MapKit
import PelagicKit

/// Tap the map to drop the dive's pin. A map pin is free for everyone.
struct PinPickerView: View {
    @Binding var coordinate: Coordinate?
    @Environment(\.dismiss) private var dismiss
    @State private var pending: CLLocationCoordinate2D?
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $camera) {
                    if let pending {
                        Marker("Dive site", systemImage: "water.waves", coordinate: pending)
                    }
                }
                .mapStyle(.hybrid(elevation: .realistic))
                .onTapGesture { point in
                    pending = proxy.convert(point, from: .local)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text(pending == nil ? "Tap the map where you dived." : "Tap again to move the pin.")
                    .font(.footnote)
                    .padding(8)
                    .background(.regularMaterial, in: Capsule())
                    .padding()
            }
            .navigationTitle("Map Pin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if coordinate != nil {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Remove", role: .destructive) {
                            coordinate = nil
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if let pending {
                            coordinate = Coordinate(latitude: pending.latitude, longitude: pending.longitude)
                        }
                        dismiss()
                    }
                    .disabled(pending == nil)
                }
            }
            .onAppear {
                if let coordinate {
                    let point = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
                    pending = point
                    camera = .region(MKCoordinateRegion(center: point, latitudinalMeters: 5_000, longitudinalMeters: 5_000))
                }
            }
        }
    }
}

#Preview("Empty") {
    @Previewable @State var coordinate: Coordinate? = nil
    PinPickerView(coordinate: $coordinate)
}

#Preview("With pin, dark") {
    @Previewable @State var coordinate: Coordinate? = SampleDives.morningReef.location.coordinate
    PinPickerView(coordinate: $coordinate)
        .preferredColorScheme(.dark)
}
