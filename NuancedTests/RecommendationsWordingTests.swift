import FaceScan
import Foundation
import Recs
import Testing
import ToneProfile
import UIKit
@testable import Nuanced

@MainActor
struct RecommendationsWordingTests {
    /// docs/research ("Wording: use and avoid"), as NuanceCatalogTests checks for the journey, plus the
    /// app's spelling.
    static let banned = [
        "uneven", "problem", "discolo", "flaw", "fix", "correct ", "brighten", "fair", "dusky", "wheatish",
        "exotic", "normal skin", "anti-age", "universal", "hard to match", "difficult", "diagnos", "color",
    ]

    /// Every string the screen shows for a loaded list.
    private func shownText(_ loaded: RecommendationsModel.Loaded) -> [String] {
        var texts = loaded.notes + [RecsWording.title(loaded.category), RecsWording.scope(loaded.category)]
        let nothing = RecsWording.nothingSuitable(loaded)
        texts += [nothing.title, nothing.text]
        if let nude = loaded.result.yourNude { texts.append(nude.note) }
        for r in loaded.result.recommendations {
            texts += [RecsWording.verdict(r.verdict).title, RecsWording.confidence(r.confidence), RecsWording.productType(r.product.productType)]
            texts += RecsWording.reasons(r)
            texts += r.nuanceFits.flatMap { [RecsWording.nuance($0.nuance), RecsWording.handling($0.handling).title, RecsWording.note($0)].compactMap(\.self) }
            texts += RecsWording.formula(r.product).flatMap { [$0.label, $0.value] }
            texts += [r.range?.summary, r.lipOpacity?.statement, r.lipOpacity?.warning].compactMap(\.self)
            for shade in [r.shade].compactMap(\.self) + r.otherShades {
                texts += [RecsWording.colourName(shade), RecsWording.method(shade.shadeColor.method)].compactMap(\.self)
            }
        }
        return texts
    }

    /// Deep and fair, with every nuance the app offers, the photo's depth and a disagreed undertone, in every
    /// category and market of the sample catalogue.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func nothingShownUsesWordsTheAppAvoids(sample: String) async throws {
        for undertoneAgreed in [true, false] {
            let profile = try RecommendationsMappingTests.profile(
                sample, nuances: JourneyState.allOptions.map(\.nuance), undertoneAgreed: undertoneAgreed)
            let model = RecommendationsModel(
                profile: profile, market: .canada,
                setup: CatalogueSetup(kind: .sample, repository: CatalogueRepository(
                    source: FakeCatalogueSource(),
                    store: CatalogueStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)))))
            for market in Market.allCases {
                for category in MakeupCategory.allCases {
                    model.market = market
                    model.category = category
                    await model.load()
                    guard case .loaded(let loaded) = model.state else {
                        Issue.record("\(sample) \(category) \(market): \(model.state)")
                        continue
                    }
                    for text in shownText(loaded) {
                        for word in Self.banned {
                            #expect(!text.lowercased().contains(word), "\(sample) \(category): \(text)")
                        }
                    }
                }
            }
        }
    }

    /// The matcher names ToneProfile's two lightest steps "very fair" and "fair"; the profile renames them.
    @Test func theDepthIsNamedAsTheProfileNamesIt() {
        for depth in [DepthLevel.veryFair, .fair, .deep] {
            let person = MatchProfile(skin: LabColor(l: 60, a: 10, b: 16), depth: depth, depthConfirmed: false, undertone: .neutral)
            let notes = RecsWording.notes(
                CatalogueMatcher().match(RecsSamples.catalogue, for: person, category: .lips, market: .canada).notes,
                person: person, undertoneSetAside: false)
            let depthNote = try? #require(notes.first { $0.hasPrefix("Your depth is still the photo's estimate") })
            #expect(depthNote?.contains("(\(ProfileWording.word(for: depth)))") == true, "\(depth): \(notes)")
            #expect(notes.allSatisfy { !$0.lowercased().contains("fair") })
        }
    }

    @Test func anUndertoneTheySetAsideIsTheirChoiceNotThePhotos() {
        let person = MatchProfile(skin: LabColor(l: 40, a: 12, b: 20), depth: .deep, depthConfirmed: true, undertone: nil)
        let raw = CatalogueMatcher().match(RecsSamples.catalogue, for: person, category: .blushBronzer, market: .canada).notes
        #expect(raw.contains { $0.hasPrefix("Your undertone wasn't clear") })

        let unclear = RecsWording.notes(raw, person: person, undertoneSetAside: false)
        #expect(unclear.contains { $0.hasPrefix("Your undertone wasn't clear from the photo") })

        let setAside = RecsWording.notes(raw, person: person, undertoneSetAside: true)
        #expect(setAside.contains { $0.hasPrefix("You said the undertone in your photo isn't yours") })
        #expect(!setAside.contains { $0.contains("wasn't clear") })
    }

    /// A nuance with no research is named once, in the profile's words, not again in Recs's ("uneven tone");
    /// its handling ("No research yet") already says the rest.
    @Test func noResearchNotesDontRenameTheNuance() {
        let person = MatchProfile(
            skin: LabColor(l: 40, a: 12, b: 20), depth: .deep, depthConfirmed: true, undertone: .neutral,
            nuances: [Recs.Nuance(kind: .unevenTone, area: .overall, source: .user)])
        let fits = CatalogueMatcher().match(RecsSamples.catalogue, for: person, category: .foundationConcealer, market: .canada)
            .recommendations.flatMap(\.nuanceFits).filter { $0.handling == .noEvidence && $0.sourceUrls.isEmpty }
        #expect(!fits.isEmpty)
        for fit in fits {
            #expect(RecsWording.note(fit) == nil)
            #expect(RecsWording.nuance(fit.nuance) == "More than one tone across the face")
        }
        var researched = fits[0]
        researched.handling = .suited
        researched.note = "Sits evenly over both tones."
        #expect(RecsWording.note(researched) == "Sits evenly over both tones.")
        researched.handling = .noEvidence
        researched.note = "Reviews don't mention it either way."
        #expect(RecsWording.note(researched) == "Reviews don't mention it either way.")
    }

    /// The range summary is shown once, as "The range", not again under "Why"; other reasons all stay.
    @Test func theRangeIsntRepeatedAsAReason() throws {
        let person = MatchProfile(skin: LabColor(l: 40, a: 12, b: 20), depth: .deep, depthConfirmed: true, undertone: .neutral)
        let recommendations = CatalogueMatcher().match(RecsSamples.catalogue, for: person, category: .foundationConcealer, market: .canada)
            .recommendations
        let ranged = try #require(recommendations.first { $0.range != nil && $0.reasons.contains($0.range!.summary) })
        #expect(RecsWording.reasons(ranged) == ranged.reasons.filter { $0 != ranged.range!.summary })
        #expect(RecsWording.reasons(ranged).count == ranged.reasons.count - 1)
        for r in recommendations where r.range == nil {
            #expect(RecsWording.reasons(r) == r.reasons)
        }
    }

    @Test func everyVerdictAndHandlingHasWordsAndARealSymbol() {
        for verdict in Verdict.allCases {
            let words = RecsWording.verdict(verdict)
            #expect(!words.title.isEmpty)
            #expect(UIImage(systemName: words.symbol) != nil, "\(words.symbol)")
        }
        for handling in [NuanceFit.Handling.suited, .workable, .conflicts, .noEvidence] {
            let words = RecsWording.handling(handling)
            #expect(!words.title.isEmpty)
            #expect(UIImage(systemName: words.symbol) != nil, "\(words.symbol)")
        }
        #expect(Set(Verdict.allCases.map { RecsWording.verdict($0).title }).count == Verdict.allCases.count)
    }

    @Test func productTypesUseTheAppsSpelling() {
        #expect(RecsWording.productType(.colorCorrector) == "Colour corrector")
        for type in ProductType.allCases {
            #expect(!RecsWording.productType(type).lowercased().contains("color"))
        }
    }

    @Test func formulaLeavesOutWhatResearchDidntFind() {
        let product = CatalogueProduct(
            id: "x", brand: "B", productName: "P", category: .lips, productType: .lipstick,
            formula: Formula(finish: .satin, coverage: .unknown, consistency: .thick, texture: "  creamy  ", hydration: .hydrating),
            wear: Wear(wearTime: "", oxidation: .doesNotOxidize, transfer: .unknown),
            firstSeenAt: .now, lastVerifiedAt: .now, shades: [])
        let rows = RecsWording.formula(product)
        #expect(rows.map(\.label) == ["Finish", "Consistency", "Texture", "Feel", "Oxidising"])
        #expect(rows.map(\.value) == ["Satin", "Thick", "Creamy", "Hydrating", "Doesn't change colour"])
    }

    @Test func coloursAreAlwaysInWordsAndOnlyWebLinksOpen() {
        let named = CatalogueShade(
            id: "s", productId: "p", shadeName: "Cocoa",
            shadeColor: ShadeColor(hex: "#5F4639", plainName: nil, method: .publishedHex, confidence: .high),
            firstSeenAt: .now, lastVerifiedAt: .now)
        #expect(RecsWording.colourName(named) == ColorNamer.name(for: LabColor(hex: "#5F4639")!))
        #expect(RecsWording.spokenColour(named).hasSuffix("hex 5 F 4 6 3 9"))

        var unknown = named
        unknown.shadeColor.hex = nil
        #expect(RecsWording.colour(unknown) == nil)
        #expect(RecsWording.spokenColour(unknown) == "No colour listed")

        #expect(RecsWording.buyURL(BuyLink(store: "S", url: "https://shop.example/p")) != nil)
        #expect(RecsWording.buyURL(BuyLink(store: "S", url: "http://shop.example/p")) == nil)
        #expect(RecsWording.buyURL(BuyLink(store: "S", url: "javascript:alert(1)")) == nil)
    }
}
