import Foundation
import ImageIO
import SwiftUI
import Vision
import PelagicKit

/// Reads logbook pages with Apple's on-device text recognition, printed and
/// handwritten. Works offline; the photo never leaves the phone.
struct VisionPageReader: PaperPageReader {
    /// Longest side given to the reader. Phone photos are larger than it
    /// needs, and every page is held in memory while it is checked.
    static let maxPixels = 3000

    /// Words the reader should expect on these pages.
    private static let vocabulary = ["Buddy", "Divemaster", "Visibility", "Nitrox", "EAN32", "PSI", "Bar", "Surface Interval", "Bottom Time", "Time In", "Time Out", "Dive No", "Max Depth", "Wetsuit", "Safety Stop"]

    nonisolated func read(_ image: Data) async throws -> PaperPage {
        guard let size = PhotoStore.metadata(of: image), let width = size.pixelWidth, let height = size.pixelHeight, height > 0 else {
            throw PhotoStore.StoreError.unreadableImage
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.customWords = Self.vocabulary
        try VNImageRequestHandler(data: image, options: [:]).perform([request])

        // Vision counts from the bottom left; pages count from the top left.
        func point(_ p: CGPoint) -> PaperPage.Point { .init(x: p.x, y: 1 - p.y) }
        let lines = (request.results ?? []).compactMap { found -> PaperPage.SlantedLine? in
            guard let best = found.topCandidates(1).first else { return nil }
            return .init(text: best.string, confidence: Double(best.confidence), topLeft: point(found.topLeft), topRight: point(found.topRight), bottomLeft: point(found.bottomLeft))
        }
        return PaperPage(lines: lines, aspect: Double(width) / Double(height))
    }

    /// An upright JPEG of a sensible size, ready to read and to show.
    static func prepared(_ image: Data) -> Data? { PhotoStore.thumbnail(of: image, maxPixels: maxPixels) }
}

extension EnvironmentValues {
    /// Reads scanned logbook pages. Previews and tests can swap it.
    @Entry var paperPageReader: any PaperPageReader = VisionPageReader()
}
