import SwiftUI
import UIKit

/// Which row of a list is swiped open. One at a time, shared by the list's
/// rows and by anything that has to stay still during a swipe.
@MainActor @Observable
final class RowSwipe {
    /// The open or moving row.
    fileprivate(set) var row: UUID?
    fileprivate(set) var offset: CGFloat = 0
    /// True while a finger is moving a row sideways.
    fileprivate(set) var isDragging = false

    static let buttonWidth: CGFloat = 88

    func close() {
        guard row != nil else { return }
        withAnimation(.snappy(duration: 0.25)) {
            offset = 0
        } completion: {
            // Unless another swipe began meanwhile.
            if self.offset == 0, !self.isDragging { self.row = nil }
        }
    }

    func drag(_ id: UUID, by translation: CGFloat, from start: CGFloat) {
        if row != id { row = id }
        isDragging = true
        let raw = min(0, start + translation)
        // Resists past the button: a long swipe never deletes by itself.
        let past = max(0, -raw - Self.buttonWidth)
        offset = past > 0 ? -(Self.buttonWidth + past / 4) : raw
    }

    func release(velocity: CGFloat) {
        isDragging = false
        if offset + velocity * 0.1 < -Self.buttonWidth / 2 {
            withAnimation(.snappy(duration: 0.25)) { offset = -Self.buttonWidth }
        } else {
            close()
        }
    }
}

extension View {
    /// Swiping left uncovers a Delete button, for rows in a scroll view
    /// (`swipeActions` works only in a `List`). `delete` runs on a
    /// tap of that button, never on the swipe itself, and may ask first.
    func swipeToDelete(id: UUID, swipe: RowSwipe, delete: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(id: id, swipe: swipe, delete: delete))
    }
}

private struct SwipeToDelete: ViewModifier {
    let id: UUID
    let swipe: RowSwipe
    let delete: () -> Void

    private var isOpen: Bool { swipe.row == id }

    func body(content: Content) -> some View {
        content
            .offset(x: isOpen ? swipe.offset : 0)
            .overlay(alignment: .trailing) {
                if isOpen {
                    Button(role: .destructive) {
                        swipe.close()
                        delete()
                    } label: {
                        Label("Delete", systemImage: "trash")
                            .labelStyle(.iconOnly)
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: RowSwipe.buttonWidth)
                            .frame(maxHeight: .infinity)
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(0, -swipe.offset))
                    .frame(maxHeight: .infinity)
                    .background(.red)
                    .clipped()
                    .transition(.identity)
                    .accessibilityHidden(true) // the row's own Delete action
                }
            }
            .clipped()
            .gesture(SidewaysPan(id: id, swipe: swipe))
            .accessibilityAction(named: Text("Delete")) { delete() }
    }
}

/// A pan that begins only when the finger moves sideways, so scrolling and
/// the Dive Log's sliding sheet keep every up and down movement.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let id: UUID
    let swipe: RowSwipe

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var id: UUID
        let swipe: RowSwipe
        var start: CGFloat = 0

        init(id: UUID, swipe: RowSwipe) {
            self.id = id
            self.swipe = swipe
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            guard abs(velocity.x) > abs(velocity.y) * 1.5 else { return false }
            // Right only closes a row that is open.
            return velocity.x < 0 || swipe.row == id
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView && other is UIPanGestureRecognizer
        }

        /// The sheet starts following a finger before this pan can tell which
        /// way it goes, so both run and the sheet stands down (`isDragging`).
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other.view is UIScrollView)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(id: id, swipe: swipe)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.id = id
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began:
            context.coordinator.start = swipe.row == id ? swipe.offset : 0
            swipe.drag(id, by: pan.translation(in: pan.view).x, from: context.coordinator.start)
        case .changed:
            swipe.drag(id, by: pan.translation(in: pan.view).x, from: context.coordinator.start)
        case .ended:
            swipe.release(velocity: pan.velocity(in: pan.view).x)
        case .cancelled, .failed:
            swipe.release(velocity: 0)
        default:
            break
        }
    }
}

#Preview("Swipe to delete, dark") {
    @Previewable @State var swipe = RowSwipe()
    let rows = [UUID(), UUID(), UUID()]
    ScrollView {
        VStack(spacing: 0) {
            ForEach(rows, id: \.self) { id in
                Text("Sample row (placeholder)")
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .swipeToDelete(id: id, swipe: swipe) {}
                Divider()
            }
        }
    }
    .preferredColorScheme(.dark)
}
