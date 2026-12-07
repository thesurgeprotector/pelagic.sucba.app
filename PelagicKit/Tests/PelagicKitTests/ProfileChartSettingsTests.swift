import Foundation
import Testing
@testable import PelagicKit

struct ProfileChartSettingsTests {
    @Test func defaultsArePressureAndTemperatureOnOneChart() {
        let settings = ProfileChartSettings()
        #expect(settings.overlays == [.pressure, .temperature])
        #expect(settings.style == .combined)
    }

    @Test func overlaysStayInCanonicalOrder() {
        var settings = ProfileChartSettings(overlays: [.temperature])
        settings.set(.heartRate, shown: true)
        settings.set(.ppo2, shown: true)
        #expect(settings.overlays == [.heartRate, .ppo2, .temperature])
        settings.set(.heartRate, shown: false)
        settings.set(.heartRate, shown: false)
        #expect(settings.overlays == [.ppo2, .temperature])
        #expect(settings.shows(.ppo2))
        #expect(!settings.shows(.rmv))
    }

    @Test func roundTripsAndSkipsUnknownValues() throws {
        let settings = ProfileChartSettings(overlays: [.rmv, .deco], style: .combined)
        let decoded = try JSONDecoder().decode(ProfileChartSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)

        let future = Data(#"{"overlays":["heartRate","gradientFactor"],"style":"hologram"}"#.utf8)
        let lenient = try JSONDecoder().decode(ProfileChartSettings.self, from: future)
        #expect(lenient.overlays == [.heartRate])
        #expect(lenient.style == .combined)
    }

    @Test func chartPositionFillsTheHeightTopDown() {
        // Depth axis points down: the highest value sits near the top (small).
        let height = 30.0
        #expect(ProfileChartSettings.chartPosition(of: 200, in: 100...200, height: height, margin: 0.1) == 3)
        #expect(ProfileChartSettings.chartPosition(of: 100, in: 100...200, height: height, margin: 0.1) == 27)
        #expect(ProfileChartSettings.chartPosition(of: 150, in: 100...200, height: height, margin: 0.1) == 15)
        // Out of range clamps; a flat line sits in the middle.
        #expect(ProfileChartSettings.chartPosition(of: 500, in: 100...200, height: height, margin: 0.1) == 3)
        #expect(ProfileChartSettings.chartPosition(of: 7, in: 7...7, height: height, margin: 0.1) == 15)
    }
}
