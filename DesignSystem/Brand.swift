import Foundation

/// Product naming. The display name is set in exactly one place:
/// `APP_DISPLAY_NAME` in Config/Brand.xcconfig. It reaches the app through
/// Info.plist (CFBundleDisplayName). Never hard-code the name in code or copy.
enum Brand {
    static let appName: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "App"

    /// Name of the paid tier, derived from the app name.
    static var proName: String { "\(appName) Pro" }
}
