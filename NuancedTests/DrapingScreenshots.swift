import FaceScan
import Foundation
import SwiftUI
import Testing
import ToneProfile
import UIKit
@testable import Nuanced

/// Walks the draping in the test host's window, from the guided opener to the season reveal, and saves
/// screenshots of every stage for review. Off by default:
///
///     TEST_RUNNER_NUANCED_DRAPING_SCREENS=<output folder> xcodebuild test -scheme Nuanced \
///         -only-testing:NuancedTests/DrapingScreenshots ...
///
/// The portraits are read from FaceScan's test fixtures by path; they're never bundled.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["NUANCED_DRAPING_SCREENS"] != nil))
struct DrapingScreenshots {
    private let output = URL(filePath: ProcessInfo.processInfo.environment["NUANCED_DRAPING_SCREENS"] ?? NSTemporaryDirectory())

    private static let people = [("deep", "portrait-1"), ("fair", "portrait-6")]

    @Test func everyStageInLightAndDark() async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (label, sample) in Self.people {
            for style in [UIUserInterfaceStyle.light, .dark] {
                try await walk("\(label)-\(style == .dark ? "dark" : "light")", sample: sample, style: style)
            }
        }
    }

    @Test func largeText() async throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try await walk("deep-light-large-text", sample: "portrait-1", style: .light, typeSize: .accessibility2, guided: false)
    }

    // MARK: - The walk

    private func walk(_ name: String, sample: String, style: UIUserInterfaceStyle, typeSize: DynamicTypeSize = .large, guided: Bool = true) async throws {
        let model = try model(sample)
        let window = try show(style: style) {
            DrapingExperience(model: model, progressStore: nil, savesToProfile: style == .dark) { _ in }
                .environment(\.dynamicTypeSize, typeSize)
        }
        defer { window.isHidden = true }

        if guided {
            // The guided opener, at its own pace: intro, the clash held, then the first flip and its sparkle.
            try await pause(0.8)
            try save(window, "\(name)-01-opener-intro")
            try await pause(2.0)
            try save(window, "\(name)-02-opener-clash")
            try await pause(2.95)
            try save(window, "\(name)-03-opener-mid-flip")
            try await pause(0.9)
            try save(window, "\(name)-04-opener-delight")
        } else {
            try await pause(1.2)
            try save(window, "\(name)-01-opener")
        }

        // They take over and continue to the planner's rounds.
        model.next()
        var round = 0
        var guardrail = 0
        while !model.sequence.isRevealed && guardrail < 12 {
            guardrail += 1
            round += 1
            let kind = model.step?.isMetal == true ? "metals" : model.step?.dimension == .faceOff ? "face-off" : "round"
            let prefix = "\(name)-\(String(format: "%02d", 4 + round))-\(kind)-\(model.step?.id ?? "")"
            try await pause(1.0)
            try save(window, "\(prefix)-a")
            if round <= 2 && guided {
                model.flip()
                try await pause(0.3)
                try save(window, "\(prefix)-b-mid-flip")
                try await pause(0.8)
                try save(window, "\(prefix)-c-flipped")
            }
            model.choose()
            try await pause(0.6)
            try save(window, "\(prefix)-d-chosen")
            model.next()
        }

        // The reveal: the held beat, the season, then the palette assembling, page by page.
        try await pause(0.6)
        try save(window, "\(name)-20-reveal-beat")
        try await pause(2.0)
        try save(window, "\(name)-21-reveal-season")
        try await pause(5.0)
        try savePages(window, "\(name)-22-reveal-palette")

        let result = try #require(model.result)
        let crop = PaletteCardContent.faceCrop(photo: model.photo, scan: model.scan)
        for includes in [false, true] {
            let card = try #require(PaletteCardRenderer.render(PaletteCardContent(result: result, faceCrop: crop, includesPhoto: includes)))
            try #require(card.pngData()).write(to: output.appending(path: "\(name)-23-card\(includes ? "-with-photo" : "").png"))
        }
    }

    // MARK: - Setup

    private func model(_ sample: String) throws -> DrapingModel {
        let scan = try Samples.result(sample)
        let fixture = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Packages/FaceScan/Tests/FaceScanTests/Fixtures/\(sample).jpg")
        let photo = try PhotoLoader.decode(Data(contentsOf: fixture))
        let profile = try ToneProfiler().profile(scan)
        return DrapingModel(script: .forPerson(profile, confirmedDepth: nil), photo: photo, scan: scan)
    }

    private func show(style: UIUserInterfaceStyle, _ screen: () -> some View) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = style
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: NavigationStack { screen() })
        window.makeKeyAndVisible()
        return window
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    private func save(_ window: UIWindow, _ name: String) throws {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(image.pngData()).write(to: output.appending(path: "\(name).png"))
    }

    private func savePages(_ window: UIWindow, _ name: String) throws {
        guard let scroll = Self.scrollViews(in: window).max(by: { $0.bounds.height < $1.bounds.height }) else {
            try save(window, name)
            return
        }
        let inset = scroll.adjustedContentInset
        let step = max(scroll.bounds.height - inset.top - inset.bottom - 80, 100)
        var offset = -inset.top
        for page in 1...12 {
            scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            try save(window, "\(name)-\(page)")
            let bottom = max(scroll.contentSize.height + inset.bottom - scroll.bounds.height, -inset.top)
            if offset >= bottom { break }
            offset = min(offset + step, bottom)
        }
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews(in:))
    }
}
