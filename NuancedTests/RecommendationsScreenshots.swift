import Foundation
import Recs
import SwiftUI
import Testing
import ToneProfile
import UIKit
@testable import Nuanced

/// Renders the recommendations screen in the test host's window and saves every scroll page, for review.
/// Off by default:
///
///     TEST_RUNNER_NUANCED_RECS_SCREENS=<output folder> xcodebuild test -scheme Nuanced \
///         -only-testing:NuancedTests/RecommendationsScreenshots ...
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["NUANCED_RECS_SCREENS"] != nil))
struct RecommendationsScreenshots {
    private let output = URL(filePath: ProcessInfo.processInfo.environment["NUANCED_RECS_SCREENS"] ?? NSTemporaryDirectory())

    /// Deep skin with depth confirmed and nuances on the lips and under the eyes; fair skin with the photo's
    /// depth and nuances on the cheeks and under the eyes.
    private static let people: [(label: String, sample: String, options: [String], depth: DepthChoice?)] = [
        ("deep", "portrait-1", ["underEyes.deeper", "lips.twoTone", "lips.dry", "chip.blush"], .asSeen),
        ("fair", "portrait-6", ["underEyes.creasing", "cheeks.texture"], nil),
    ]

    @Test func profilesInLightAndDark() async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for person in Self.people {
            let profile = try profile(person)
            for style in [UIUserInterfaceStyle.light, .dark] {
                for category in [MakeupCategory.lips, .foundationConcealer, .blushBronzer, .eyes] {
                    let name = "\(person.label)-\(style == .dark ? "dark" : "light")-\(category.rawValue)"
                    try await capture(name, style: style) {
                        RecommendationsScreen(profile: profile, category: category, setup: sampleSetup(), defaults: defaults())
                    }
                }
            }
        }
    }

    @Test func largeTextAndStates() async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let deep = try profile(Self.people[0])
        try await capture("deep-light-lips-large-text", style: .light) {
            RecommendationsScreen(profile: deep, setup: sampleSetup(), defaults: defaults())
                .environment(\.dynamicTypeSize, .accessibility2)
        }
        try await capture("state-unavailable", style: .light, pages: 1) {
            RecommendationsScreen(profile: deep, setup: try offlineSetup(stored: false), defaults: defaults())
        }
        try await capture("state-stale-live", style: .light, pages: 1) {
            RecommendationsScreen(profile: deep, setup: try offlineSetup(stored: true), defaults: defaults())
        }
        var unmeasured = deep
        unmeasured.latest.colourProfile = nil
        try await capture("state-needs-scan", style: .dark, pages: 1) {
            RecommendationsScreen(profile: unmeasured, setup: sampleSetup(), defaults: defaults())
        }
    }

    // MARK: Setup

    private func profile(_ person: (label: String, sample: String, options: [String], depth: DepthChoice?)) throws -> PersonalProfile {
        let nuances = person.options.compactMap { JourneyState.option(id: $0)?.nuance }
        var profile = try RecommendationsMappingTests.profile(person.sample, nuances: nuances, undertoneAgreed: true)
        if let choice = person.depth, let level = profile.latest.colourProfile?.depth.level {
            profile.confirmedDepth = DepthConfirmation(choice: choice, level: level)
        }
        return profile
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "RecommendationsScreenshots-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func defaults() -> UserDefaults {
        let name = "RecommendationsScreenshots-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.set(Market.canada.rawValue, forKey: RecommendationsScreen.marketKey)
        return defaults
    }

    private func sampleSetup() -> CatalogueSetup {
        CatalogueSetup(kind: .sample, repository: CatalogueRepository(source: FakeCatalogueSource(), store: CatalogueStore(directory: directory())))
    }

    private struct Offline: CatalogueSource {
        func download(category: MakeupCategory, market: Market) async throws -> CatalogueDownload {
            throw URLError(.notConnectedToInternet)
        }
    }

    /// A live setup with no connection; `stored` keeps a lips catalogue from ten days ago.
    private func offlineSetup(stored: Bool) throws -> CatalogueSetup {
        let store = CatalogueStore(directory: directory())
        if stored {
            try store.save(StoredCatalogue(
                category: .lips, market: .canada, downloadedAt: Date(timeIntervalSinceNow: -10 * 24 * 3600),
                products: RecsSamples.catalogue.filter { $0.category == .lips }))
        }
        return CatalogueSetup(
            kind: .live(projectURL: URL(string: "https://example.supabase.co")!),
            repository: CatalogueRepository(source: Offline(), store: store))
    }

    // MARK: Capture

    private func capture(_ name: String, style: UIUserInterfaceStyle, pages: Int = 25, _ screen: () throws -> some View) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = style
        window.windowLevel = .alert + 1
        let content = try screen()
        window.rootViewController = UIHostingController(rootView: NavigationStack { content })
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1.5))

        // The screen's own scroll view is the tallest; the navigation bar has small ones of its own.
        let scroll = try #require(Self.scrollViews(in: window).max { $0.bounds.height < $1.bounds.height }, "no scroll view in \(name)")
        let inset = scroll.adjustedContentInset
        let step = scroll.bounds.height - inset.top - inset.bottom - 80
        try #require(step > 100, "scroll view too short in \(name)")
        var offset = -inset.top
        for page in 1...pages {
            scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            try await Task.sleep(for: .milliseconds(350))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try #require(image.pngData()).write(to: output.appending(path: "\(name)-\(page).png"))
            let bottom = max(scroll.contentSize.height + inset.bottom - scroll.bounds.height, -inset.top)
            if offset >= bottom { break }
            offset = min(offset + step, bottom)
        }
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews(in:))
    }
}
