import SwiftUI

/// A scanned page to read alongside the form: pinch or double tap to zoom,
/// drag to move. Starts as wide as the screen, at the top of the page.
struct ZoomablePage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> PageScrollView { PageScrollView(image: image) }
    func updateUIView(_ view: PageScrollView, context: Context) { view.show(image) }

    final class PageScrollView: UIScrollView, UIScrollViewDelegate {
        private let page = UIImageView()
        private var fittedWidth: CGFloat = 0

        init(image: UIImage) {
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 5
            backgroundColor = .secondarySystemBackground
            page.isUserInteractionEnabled = true
            addSubview(page)
            let tap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
            tap.numberOfTapsRequired = 2
            page.addGestureRecognizer(tap)
            isAccessibilityElement = true
            accessibilityTraits = .image
            accessibilityLabel = String(localized: "The scanned page")
            show(image)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used from a storyboard") }

        func show(_ image: UIImage) {
            guard page.image !== image else { return }
            page.image = image
            fittedWidth = 0
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let image = page.image, bounds.width > 0, bounds.width != fittedWidth else { return }
            fittedWidth = bounds.width
            zoomScale = 1
            page.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.width * image.size.height / max(1, image.size.width))
            contentSize = page.frame.size
            contentOffset = .zero
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }

        @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 {
                setZoomScale(1, animated: true)
            } else {
                let point = tap.location(in: page)
                let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
                zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}
