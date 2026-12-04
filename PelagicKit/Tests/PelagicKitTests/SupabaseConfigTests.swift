import Foundation
import Testing
@testable import PelagicKit

struct SupabaseConfigTests {
    private func plist(url: String, key: String) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: ["SUPABASE_URL": url, "SUPABASE_ANON_KEY": key],
            format: .xml,
            options: 0
        )
    }

    @Test func decodesValidConfig() throws {
        let config = try SupabaseConfig.decode(plistData: plist(url: "https://abc.supabase.co", key: "anon-key"))
        #expect(config.url.absoluteString == "https://abc.supabase.co")
        #expect(config.anonKey == "anon-key")
    }

    @Test func rejectsUneditedExample() throws {
        #expect(throws: SupabaseConfigError.placeholderValues) {
            try SupabaseConfig.decode(plistData: plist(url: "https://REPLACE_ME.supabase.co", key: "REPLACE_ME"))
        }
    }

    @Test func rejectsNonHTTPS() throws {
        #expect(throws: SupabaseConfigError.invalidURL("http://abc.supabase.co")) {
            try SupabaseConfig.decode(plistData: plist(url: "http://abc.supabase.co", key: "k"))
        }
    }

    @Test func rejectsEmptyKey() throws {
        #expect(throws: SupabaseConfigError.missingKey) {
            try SupabaseConfig.decode(plistData: plist(url: "https://abc.supabase.co", key: "  "))
        }
    }

    @Test func rejectsGarbage() {
        #expect(throws: SupabaseConfigError.malformed) {
            try SupabaseConfig.decode(plistData: Data("not a plist".utf8))
        }
    }

    @Test func missingFileIsReported() {
        let url = URL(fileURLWithPath: "/nonexistent/SupabaseConfig.plist")
        #expect(throws: SupabaseConfigError.fileMissing) {
            try SupabaseConfig.load(from: url)
        }
    }

    @Test func backendEndpoints() {
        let backend = SupabaseBackend(config: SupabaseConfig(url: URL(string: "https://abc.supabase.co")!, anonKey: "k"))
        #expect(backend.restURL.absoluteString == "https://abc.supabase.co/rest/v1")
        #expect(backend.authURL.absoluteString == "https://abc.supabase.co/auth/v1")
        #expect(backend.storageURL.absoluteString == "https://abc.supabase.co/storage/v1")
    }
}
