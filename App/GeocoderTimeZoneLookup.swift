import CoreLocation
import PelagicKit

/// The time zone at a place, from Apple's geocoder (needs a connection).
/// Returns nil where the geocoder finds nothing, such as open sea.
struct GeocoderTimeZoneLookup: PlaceTimeZoneLookup {
    func timeZone(at coordinate: Coordinate) async throws -> TimeZone? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        do {
            let placemarks = try await CLGeocoder().reverseGeocodeLocation(location)
            return placemarks.first?.timeZone
        } catch let error as CLError where error.code == .geocodeFoundNoResult {
            return nil
        }
    }
}
