import Foundation
import os
import Recs
import ToneProfile

/// Recommendations for one category and market: reads the catalogue, matches the person on the phone, and
/// says honestly where the products came from.
@Observable
final class RecommendationsModel {
    enum State: Equatable {
        case loading
        /// The latest scan has no colour reading to match against.
        case needsScan
        /// Nothing saved on the phone yet and the catalogue couldn't be downloaded.
        case unavailable
        case loaded(Loaded)
    }

    struct Loaded: Equatable {
        let category: MakeupCategory
        let market: Market
        let result: MatchResult
        /// About the list as a whole, in the app's words.
        let notes: [String]
        /// An older saved copy, because a newer one couldn't be downloaded.
        let isStale: Bool
        let downloadedAt: Date

        /// Everything rated above skip, best first.
        var suggestions: [Recommendation] { result.recommendations.filter { $0.verdict != .skip } }
        /// Ranges that don't make their shade. Shown, never hidden.
        var gaps: [Recommendation] { result.recommendations.filter { $0.verdict == .skip } }
        var nothingSuitable: Bool { suggestions.isEmpty }
    }

    /// What a load depends on; the screen loads again whenever it changes.
    struct Request: Hashable {
        let category: MakeupCategory
        let market: Market
        let attempt: Int
    }

    var category: MakeupCategory = .lips
    var market: Market
    private(set) var state: State = .loading
    private var attempt = 0

    var request: Request { Request(category: category, market: market, attempt: attempt) }
    var isSample: Bool { setup.isSample }

    @ObservationIgnored private let person: MatchProfile?
    @ObservationIgnored private let undertoneSetAside: Bool
    @ObservationIgnored private let setup: CatalogueSetup
    @ObservationIgnored private let logger = Logger(subsystem: AppInfo.subsystem, category: "recs")

    init(profile: PersonalProfile, market: Market, setup: CatalogueSetup = .shared) {
        person = MatchProfile(profile)
        undertoneSetAside = profile.undertoneAgreed == false && profile.latest.colourProfile?.undertone.isStated == true
        self.market = market
        self.setup = setup
    }

    func retry() {
        attempt += 1
    }

    /// Loads the current request. A newer request (another category or market) wins over an older one
    /// still in flight.
    func load() async {
        guard let person else {
            state = .needsScan
            return
        }
        let request = request
        state = .loading
        do {
            let snapshot = try await setup.repository.catalogue(for: request.category, market: request.market)
            if !snapshot.problems.isEmpty {
                logger.error("Catalogue: \(snapshot.problems.joined(separator: "; "), privacy: .public)")
            }
            guard request == self.request, !Task.isCancelled else { return }
            let result = await Self.match(snapshot.products, person: person, category: request.category, market: request.market)
            guard request == self.request, !Task.isCancelled else { return }
            state = .loaded(Loaded(
                category: request.category, market: request.market, result: result,
                notes: RecsWording.notes(result.notes, person: person, undertoneSetAside: undertoneSetAside),
                isStale: snapshot.isStale, downloadedAt: snapshot.downloadedAt
            ))
        } catch {
            guard request == self.request, !Task.isCancelled else { return }
            logger.error("Catalogue unavailable: \(String(describing: error), privacy: .public)")
            state = .unavailable
        }
    }

    /// Off the main thread: a full catalogue is hundreds of shades.
    @concurrent
    nonisolated private static func match(
        _ products: [CatalogueProduct], person: MatchProfile, category: MakeupCategory, market: Market
    ) async -> MatchResult {
        CatalogueMatcher().match(products, for: person, category: category, market: market)
    }
}
