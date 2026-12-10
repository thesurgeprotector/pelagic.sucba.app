import Foundation
import Testing
@testable import PelagicKit

/// "Move and Scale" for the profile photo: which square of the photo ends
/// up in the round avatar.
struct AvatarCropTests {
    @Test func unmovedLandscapePhotoCropsTheCentreSquare() {
        let crop = AvatarCrop(imageWidth: 400, imageHeight: 300, viewport: 300)
        let rect = crop.cropRect
        #expect(rect.side == 300)
        #expect(rect.x == 50)
        #expect(rect.y == 0)
    }

    @Test func zoomingInCropsASmallerSquare() {
        // Zoom 2 on a square photo shows its middle half.
        let crop = AvatarCrop(imageWidth: 300, imageHeight: 300, viewport: 150, zoom: 2)
        let rect = crop.cropRect
        #expect(rect.side == 150)
        #expect(rect.x == 75)
        #expect(rect.y == 75)
    }

    @Test func draggingRightShowsTheLeftOfThePhoto() {
        // 400x300 at viewport 300: scale 1 point per pixel, 50 px spare each side.
        let crop = AvatarCrop(imageWidth: 400, imageHeight: 300, viewport: 300, offsetX: 30)
        #expect(crop.cropRect.x == 20)
    }

    @Test func thePhotoAlwaysCoversTheCircle() {
        let crop = AvatarCrop(imageWidth: 400, imageHeight: 300, viewport: 300, zoom: 0.5, offsetX: 500, offsetY: -80).clamped()
        #expect(crop.zoom == 1)
        #expect(crop.offsetX == 50)
        #expect(crop.offsetY == 0)
        let rect = crop.cropRect
        #expect(rect.x == 0)
        #expect(rect.y == 0)
        #expect(rect.side == 300)
    }

    @Test func zoomStopsAtTheMaximum() {
        let crop = AvatarCrop(imageWidth: 1000, imageHeight: 1000, viewport: 100, zoom: 50).clamped()
        #expect(crop.zoom == AvatarCrop.maxZoom)
    }

    @Test func portraitPhotoMovesUpAndDownOnly() {
        let crop = AvatarCrop(imageWidth: 300, imageHeight: 600, viewport: 300, offsetX: 40, offsetY: 400).clamped()
        #expect(crop.offsetX == 0)
        #expect(crop.offsetY == 150)
        #expect(crop.cropRect.y == 0)
    }
}

struct DiverTaglineTests {
    @Test func taglineIsOneTrimmedLineOfAtMost50Characters() {
        #expect(DiverProfile.cleanTagline("  Cold water,\nwarm heart  ") == "Cold water, warm heart")
        let long = String(repeating: "a", count: 70)
        #expect(DiverProfile.cleanTagline(long).count == DiverProfile.taglineLimit)
        #expect(DiverProfile(tagline: long).tagline.count == 50)
    }

    @Test func profilesSavedBeforeTaglinesStillLoad() throws {
        let json = #"{"name":"Diver A","hasPhoto":false,"certifications":[]}"#
        let profile = try JSONDecoder().decode(DiverProfile.self, from: Data(json.utf8))
        #expect(profile.tagline == "")
        #expect(profile.name == "Diver A")
    }

    @Test func taglineRoundTrips() throws {
        let profile = DiverProfile(name: "Diver A", tagline: "Wrecks and nudibranchs")
        let back = try JSONDecoder().decode(DiverProfile.self, from: JSONEncoder().encode(profile))
        #expect(back == profile)
    }
}
