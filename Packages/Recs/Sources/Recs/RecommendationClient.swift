import Foundation

/// Fetches recommendations. The real implementation (calling the `recommend` Edge Function with the
/// signed-in user's token) belongs in the app; this package only defines the shape.
public protocol RecommendationClient: Sendable {
    func recommendations(for request: RecRequest) async throws -> RecResponse
}

/// Returns a fixed response, for previews and tests.
public struct FakeRecommendationClient: RecommendationClient {
    public var response: RecResponse

    public init(response: RecResponse = RecsSamples.response) {
        self.response = response
    }

    public func recommendations(for request: RecRequest) async throws -> RecResponse {
        response
    }
}

public enum RecsSamples {
    /// A hand-written response in the server's exact format: three lip products for an extra-deep profile
    /// with two-tone lips and dry lips. Brands, shades, prices and URLs are fictional.
    public static let response: RecResponse = {
        guard let url = Bundle.module.url(forResource: "sample-response", withExtension: "json") else {
            fatalError("sample-response.json is missing from the Recs bundle")
        }
        do {
            return try RecsJSON.decoder().decode(RecResponse.self, from: Data(contentsOf: url))
        } catch {
            fatalError("sample-response.json doesn't decode: \(error)")
        }
    }()
}
