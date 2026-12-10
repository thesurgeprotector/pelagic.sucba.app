import SwiftUI
import PelagicKit

/// "Move and Scale": drag and pinch the photo inside the circle, like the
/// Contacts app. The crop math lives in `AvatarCrop`.
struct AvatarCropView: View {
    /// The upright photo (`DiverProfileStore.preparedOriginal`).
    let imageData: Data
    let onChoose: (AvatarCrop) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var crop: AvatarCrop?
    @State private var dragStart: (x: Double, y: Double)?
    @State private var zoomStart: Double?

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let diameter = max(120, min(proxy.size.width, proxy.size.height) - 40)
                ZStack {
                    Color.black.ignoresSafeArea()
                    if let image = UIImage(data: imageData) {
                        let current = crop ?? AvatarCrop(imageWidth: image.size.width * image.scale, imageHeight: image.size.height * image.scale, viewport: diameter)
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: current.displayedWidth, height: current.displayedHeight)
                            .offset(x: current.offsetX, y: current.offsetY)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                            .overlay { mask(diameter: diameter, in: proxy.size) }
                            .contentShape(Rectangle())
                            .gesture(drag(current).simultaneously(with: pinch(current)))
                            .onAppear { crop = current }
                            .onChange(of: diameter) { _, new in crop?.viewport = new; crop = crop?.clamped() }
                            .accessibilityElement()
                            .accessibilityLabel(Text("Your photo inside the circle"))
                            .accessibilityHint(Text("Drag to move it, pinch to zoom."))
                    } else {
                        ContentUnavailableView("Can't Show This Photo", systemImage: "photo.badge.exclamationmark",
                                               description: Text("Try picking another photo."))
                            .foregroundStyle(.white)
                    }
                }
            }
            .navigationTitle("Move and Scale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Choose") {
                        if let crop { onChoose(crop.clamped()) }
                        dismiss()
                    }
                    .disabled(crop == nil)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    /// Dims everything outside the circle and outlines it.
    private func mask(diameter: CGFloat, in size: CGSize) -> some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.55))
                .reverseMask { Circle().frame(width: diameter, height: diameter) }
            Circle().stroke(.white.opacity(0.8), lineWidth: 1).frame(width: diameter, height: diameter)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func drag(_ current: AvatarCrop) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? (x: current.offsetX, y: current.offsetY)
                dragStart = start
                var next = crop ?? current
                next.offsetX = start.x + value.translation.width
                next.offsetY = start.y + value.translation.height
                crop = next.clamped()
            }
            .onEnded { _ in dragStart = nil }
    }

    private func pinch(_ current: AvatarCrop) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomStart ?? current.zoom
                zoomStart = start
                var next = crop ?? current
                next.zoom = start * value.magnification
                crop = next.clamped()
            }
            .onEnded { _ in zoomStart = nil }
    }
}

private extension View {
    /// Shows this view everywhere except where `mask` is drawn.
    func reverseMask<Mask: View>(@ViewBuilder _ mask: () -> Mask) -> some View {
        self.mask {
            Rectangle().overlay { mask().blendMode(.destinationOut) }.compositingGroup()
        }
    }
}

#if DEBUG
/// A made-up gradient "photo" so the previews need no bundled image.
private func samplePhoto(width: CGFloat = 900, height: CGFloat = 600) -> Data {
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; return format
    }())
    return renderer.jpegData(withCompressionQuality: 0.8) { context in
        let colors = [UIColor.systemTeal.cgColor, UIColor.systemBlue.cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        UIColor.white.withAlphaComponent(0.7).setFill()
        context.cgContext.fillEllipse(in: CGRect(x: width / 2 - 120, y: height / 2 - 120, width: 240, height: 240))
    }
}

#Preview("Move and scale") {
    AvatarCropView(imageData: samplePhoto()) { _ in }
}

#Preview("Move and scale, portrait, dark") {
    AvatarCropView(imageData: samplePhoto(width: 600, height: 1000)) { _ in }
        .preferredColorScheme(.dark)
}

#Preview("Move and scale, unreadable photo") {
    AvatarCropView(imageData: Data()) { _ in }
}
#endif
