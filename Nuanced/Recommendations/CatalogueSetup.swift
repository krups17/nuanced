import Foundation
import Recs

/// Where products come from: the bundled sample catalogue, or the live one. This is the one switch.
///
/// The live catalogue is used only when the app's Info.plist carries both `NuancedCatalogueHost` (the
/// project's host, e.g. `abcd.supabase.co`) and `NuancedCatalogueKey` (its publishable or anon key), set
/// from build settings rather than written in code. Without them nothing is downloaded and the fictional
/// sample products are shown, labelled as samples. A secret or service-role key is refused.
nonisolated struct CatalogueSetup: Sendable {
    enum Kind: Equatable, Sendable {
        /// `RecsSamples.catalogue`: fictional products for showing how matching works.
        case sample
        case live(projectURL: URL)
    }

    static let hostKey = "NuancedCatalogueHost"
    static let apiKeyKey = "NuancedCatalogueKey"

    let kind: Kind
    let repository: CatalogueRepository

    var isSample: Bool { kind == .sample }

    init(kind: Kind, repository: CatalogueRepository) {
        self.kind = kind
        self.repository = repository
    }

    /// - Parameters:
    ///   - info: the app's Info.plist values.
    ///   - directory: where downloaded catalogues are kept. Sample and live copies are kept apart, so
    ///     sample products can never be shown as real ones after the switch.
    init(info: [String: Any], directory: URL) {
        if let live = Self.liveSettings(info) {
            self.init(kind: .live(projectURL: live.url), repository: CatalogueRepository(
                source: SupabaseCatalogueSource(projectURL: live.url, apiKey: live.key),
                store: CatalogueStore(directory: directory.appending(path: "Live", directoryHint: .isDirectory))
            ))
        } else {
            self.init(kind: .sample, repository: CatalogueRepository(
                source: FakeCatalogueSource(),
                store: CatalogueStore(directory: directory.appending(path: "Sample", directoryHint: .isDirectory))
            ))
        }
    }

    /// The app's catalogue, shared so screens asking at once share one download.
    static let shared: CatalogueSetup = {
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.temporaryDirectory
        return CatalogueSetup(
            info: Bundle.main.infoDictionary ?? [:],
            directory: support.appending(path: "Catalogue", directoryHint: .isDirectory)
        )
    }()

    /// Both values present, a bare host, and a key that's safe to ship in an app; otherwise `nil`.
    static func liveSettings(_ info: [String: Any]) -> (url: URL, key: String)? {
        let host = (info[hostKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key = (info[apiKeyKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !host.isEmpty, !key.isEmpty,
              let url = URL(string: "https://\(host)"), url.host() == host,
              isPublicKey(key)
        else { return nil }
        return (url, key)
    }

    /// A publishable key (`sb_publishable_…`) or a legacy key whose role is `anon`. Secret keys
    /// (`sb_secret_…`) and legacy `service_role` keys bypass row-level security, so they're never used.
    static func isPublicKey(_ key: String) -> Bool {
        if key.hasPrefix("sb_publishable_") { return true }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return false }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return claims["role"] as? String == "anon"
    }
}

extension Market {
    /// Canada or the US from the phone's region; anywhere else starts on Canada and can be switched.
    nonisolated static func from(region: Locale.Region?) -> Market {
        region == .unitedStates ? .unitedStates : .canada
    }
}
