import Foundation

/// The math behind "Move and Scale" for the profile photo: a round window of
/// diameter `viewport` over an image the diver drags and pinches. The image
/// always covers the window, so the saved photo never has empty edges.
///
/// All lengths are in the window's points except `imageWidth`/`imageHeight`
/// and the crop result, which are image pixels (after EXIF orientation).
public struct AvatarCrop: Sendable, Equatable {
    public var imageWidth: Double
    public var imageHeight: Double
    /// Diameter of the round window, points.
    public var viewport: Double
    /// 1 = the image just fills the window (short side = diameter).
    public var zoom: Double
    /// Image centre relative to the window centre, points. Right/down positive.
    public var offsetX: Double
    public var offsetY: Double

    /// Pinching in further than this shows too few pixels to look sharp.
    public static let maxZoom = 5.0

    public init(imageWidth: Double, imageHeight: Double, viewport: Double, zoom: Double = 1, offsetX: Double = 0, offsetY: Double = 0) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.viewport = viewport
        self.zoom = zoom
        self.offsetX = offsetX
        self.offsetY = offsetY
    }

    /// Points per image pixel at the current zoom.
    public var scale: Double {
        guard imageWidth > 0, imageHeight > 0 else { return 1 }
        return viewport / min(imageWidth, imageHeight) * zoom
    }

    /// Size the image is drawn at, points.
    public var displayedWidth: Double { imageWidth * scale }
    public var displayedHeight: Double { imageHeight * scale }

    /// Zoom kept between 1 and `maxZoom`, and the image moved back so it
    /// still covers the window.
    public func clamped() -> AvatarCrop {
        var copy = self
        copy.zoom = min(max(zoom, 1), Self.maxZoom)
        let maxX = max(0, (copy.displayedWidth - viewport) / 2)
        let maxY = max(0, (copy.displayedHeight - viewport) / 2)
        copy.offsetX = min(max(offsetX, -maxX), maxX)
        copy.offsetY = min(max(offsetY, -maxY), maxY)
        return copy
    }

    /// The square of the image, in pixels, that shows inside the window.
    public var cropRect: (x: Double, y: Double, side: Double) {
        let c = clamped()
        let s = c.scale
        let side = min(viewport / s, min(imageWidth, imageHeight))
        let left = viewport / 2 + c.offsetX - c.displayedWidth / 2
        let top = viewport / 2 + c.offsetY - c.displayedHeight / 2
        let x = min(max(-left / s, 0), imageWidth - side)
        let y = min(max(-top / s, 0), imageHeight - side)
        return (x, y, side)
    }
}
