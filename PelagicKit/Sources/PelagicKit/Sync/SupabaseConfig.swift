import Foundation

/// Supabase project URL and anon (public) key, read from a gitignored plist.
/// Copy Config/SupabaseConfig.example.plist to Resources/SupabaseConfig.plist
/// and fill it in. Only ever put the anon key here, never the service role key.
public struct SupabaseConfig: Sendable, Equatable {
    public static let resourceName = "SupabaseConfig"

    public let url: URL
    public let anonKey: String

    public init(url: URL, anonKey: String) {
        self.url = url
        self.anonKey = anonKey
    }

    public static func load(from fileURL: URL) throws(SupabaseConfigError) -> SupabaseConfig {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw .fileMissing
        }
        return try decode(plistData: data)
    }

    public static func decode(plistData: Data) throws(SupabaseConfigError) -> SupabaseConfig {
        let raw: RawConfig
        do {
            raw = try PropertyListDecoder().decode(RawConfig.self, from: plistData)
        } catch {
            throw .malformed
        }

        let urlString = raw.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = raw.anonKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if urlString.contains(placeholderMarker) || key.contains(placeholderMarker) {
            throw .placeholderValues
        }
        guard let url = URL(string: urlString), url.scheme == "https", url.host() != nil else {
            throw .invalidURL(urlString)
        }
        guard !key.isEmpty else { throw .missingKey }

        return SupabaseConfig(url: url, anonKey: key)
    }

    /// Marker used in the example file so an unedited copy is caught.
    static let placeholderMarker = "REPLACE_ME"

    private struct RawConfig: Decodable {
        let url: String
        let anonKey: String

        enum CodingKeys: String, CodingKey {
            case url = "SUPABASE_URL"
            case anonKey = "SUPABASE_ANON_KEY"
        }
    }
}

public enum SupabaseConfigError: Error, Equatable, Sendable {
    case fileMissing
    case malformed
    case placeholderValues
    case invalidURL(String)
    case missingKey
}
