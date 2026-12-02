import FaceScan
import Foundation
import Testing
@testable import Nuanced

/// A small adaptive script: two rounds in order, a third only when "a1" was picked, then metals.
private enum Fixture {
    static func cloth(_ id: String, _ guess: DrapeGuess = .fine) -> DrapeCloth {
        DrapeCloth(swatch: DrapingSamples.swatch(id, id, "#808080", "neutral"), guess: guess, why: "About \(id).")
    }

    static func step(_ id: String, _ cloths: [DrapeCloth], _ dimension: DrapingDimension = .undertone) -> DrapeStep {
        DrapeStep(id: id, question: "Which one makes you glow?", teaches: "", cloths: cloths, dimension: dimension)
    }

    static let opener = step("opener", [cloth("o-good1", .flattering), cloth("o-clash", .unflattering), cloth("o-good2", .flattering)], .overall)
    static let a = step("a", [cloth("a1", .flattering), cloth("a2"), cloth("a3", .unflattering)])
    static let b = step("b", [cloth("b1"), cloth("b2", .flattering)], .chroma)
    static let extra = step("extra", [cloth("x1"), cloth("x2")], .faceOff)
    static let metals = step("metals", [cloth("gold", .flattering), cloth("silver")], .metal)

    static func next(_ choices: [DrapingChoice]) -> DrapeStep? {
        let answered = Set(choices.map(\.roundID))
        if !answered.contains("a") { return a }
        if !answered.contains("b") { return b }
        if choices.contains(DrapingChoice(roundID: "a", chosenColorID: "a1")) && !answered.contains("extra") { return extra }
        return nil
    }

    static let script = DrapingScript(
        opener: opener,
        nextRound: { next($0) },
        metals: metals,
        predicted: SeasonResult(season: .softAutumn, runnerUp: nil, confidence: 0.5, reasons: [], basis: .photoEstimate),
        verdict: { _ in SeasonResult(season: .softAutumn, runnerUp: nil, confidence: 0.5, reasons: [], basis: .yourChoices) },
        palette: { _ in DrapingSamples.script(.soft).palette([]) }
    )

    static func advance(_ sequence: inout DrapingSequence, skipping: Bool = false) {
        sequence.advance(skipping: skipping) { script.upcoming(after: $0, shown: $1) }
    }

    /// Flips until `id` is on top, then picks it. Rounds are stacked in a shuffled order.
    @discardableResult
    static func pick(_ sequence: inout DrapingSequence, _ id: String) -> DrapeCloth? {
        for _ in 0..<(sequence.current?.cloths.count ?? 0) where sequence.top?.id != id {
            sequence.lift()
        }
        return sequence.top?.id == id ? sequence.choose() : nil
    }
}

struct DrapingSequenceTests {
    @Test func openerShowsTheClashFirstThenStopsAtTheEnd() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        #expect(sequence.stage == .opener)
        #expect(sequence.stack.map(\.id) == ["o-clash", "o-good1", "o-good2"])
        let picked = sequence.choose()
        #expect(picked == nil, "the opener doesn't ask")
        let first = sequence.lift()
        #expect(first)
        #expect(sequence.top?.id == "o-good1")
        let second = sequence.lift()
        #expect(second)
        #expect(!sequence.canLift && sequence.openerFinished)
        let third = sequence.lift()
        #expect(!third, "the last opener drape stays")
        #expect(sequence.topPosition == 3)
        let putBack = sequence.putBack()
        #expect(putBack)
        #expect(sequence.top?.id == "o-good1")
    }

    @Test func roundsGoRoundAndRound() throws {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence)
        #expect(sequence.stage == .round(answered: 0))
        let order = try #require(sequence.current?.cloths.map(\.id))
        #expect(Set(order) == ["a1", "a2", "a3"])
        #expect(sequence.stack.map(\.id) == order)
        for _ in 0..<3 { sequence.lift() }
        #expect(sequence.stack.map(\.id) == order, "wrapped back to the first")
        sequence.lift()
        #expect(sequence.stack.map(\.id) == Array(order[1...]) + [order[0]])
        #expect(sequence.topPosition == 2)
        for _ in 0..<4 { sequence.putBack() }
        #expect(!sequence.canPutBack)
        #expect(sequence.top?.id == order[0])
    }

    /// The planner lists its expected best last (and some answers first); the stack mustn't, or always
    /// taking the top drape would steer everyone the same way.
    @Test func roundsAreStackedInASessionOrderNotThePlanners() throws {
        func firstOnTop(seed: UInt64) -> String? {
            var sequence = DrapingSequence(opener: Fixture.opener, seed: seed)
            Fixture.advance(&sequence)
            return sequence.top?.id
        }
        let tops = Set((0..<40).compactMap { firstOnTop(seed: UInt64($0) &* 0x9E37_79B9) })
        #expect(tops == ["a1", "a2", "a3"], "each drape comes first in some sessions")

        // Within a session the order is fixed: the same after going back and forward, and after resuming.
        var sequence = DrapingSequence(opener: Fixture.opener, seed: 7)
        Fixture.advance(&sequence)
        let order = try #require(sequence.current?.cloths.map(\.id))
        sequence.back()
        Fixture.advance(&sequence)
        #expect(sequence.current?.cloths.map(\.id) == order)
        let saved = try JSONDecoder().decode(DrapingSequence.self, from: JSONEncoder().encode(sequence))
        #expect(DrapingSequence(opener: Fixture.opener, seed: 99).resuming(saved).current?.cloths.map(\.id) == order)
        // The opener keeps its clash-first order.
        #expect(DrapingSequence(opener: Fixture.opener, seed: 3).stack.first?.id == "o-clash")
    }

    @Test func fullPathRecordsChoicesInOrder() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence)
        var picked = Fixture.pick(&sequence, "a1")
        #expect(picked?.id == "a1")
        Fixture.advance(&sequence)
        #expect(sequence.stage == .round(answered: 1))
        picked = Fixture.pick(&sequence, "b2")
        #expect(picked?.id == "b2")
        Fixture.advance(&sequence)
        #expect(sequence.current?.id == "extra", "a1 opens the extra round")
        picked = Fixture.pick(&sequence, "x1")
        #expect(picked?.id == "x1")
        Fixture.advance(&sequence)
        #expect(sequence.stage == .metals)
        picked = Fixture.pick(&sequence, "gold")
        #expect(picked?.id == "gold")
        Fixture.advance(&sequence)
        #expect(sequence.stage == .reveal)
        #expect(sequence.isRevealed)
        #expect(sequence.orderedChoices.map(\.chosenColorID) == ["a1", "b2", "x1", "gold"])
        #expect(sequence.orderedChoices.last?.roundID == "metals")
        #expect(sequence.skipped.isEmpty)
    }

    @Test func choosingAgainReplacesThePick() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence)
        Fixture.pick(&sequence, "a1")
        Fixture.pick(&sequence, "a2")
        #expect(sequence.choice?.id == "a2")
        #expect(sequence.orderedChoices == [DrapingChoice(roundID: "a", chosenColorID: "a2")])
    }

    @Test func skippingMovesOnWithoutAPick() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence, skipping: true)
        #expect(sequence.stage == .round(answered: 0), "skipping the opener goes to the first round")
        sequence.choose()
        Fixture.advance(&sequence, skipping: true)
        #expect(sequence.skipped == ["a"])
        #expect(sequence.orderedChoices.isEmpty, "skipping drops the pick")
        #expect(sequence.current?.id == "b", "a skipped round doesn't come straight back")
        Fixture.advance(&sequence)
        #expect(sequence.skipped == ["a", "b"], "moving on unanswered counts as skipped")
        // The skipped "a" goes to the planner as skipped, never as a stand-in pick: the photo's best
        // guess (a1) would have opened the extra round.
        #expect(sequence.stage == .metals)
        Fixture.advance(&sequence, skipping: true)
        #expect(sequence.isRevealed)
        #expect(sequence.orderedChoices.isEmpty)
    }

    /// The planner is told which shown rounds were skipped, alongside the real picks.
    @Test func thePlannerHearsAboutSkipsNotStandIns() {
        let echo = DrapingScript(
            opener: Fixture.opener,
            nextRound: { choices in
                Fixture.step(choices.map { "\($0.roundID)=\($0.chosenColorID)" }.joined(separator: ","), [Fixture.cloth("e")])
            },
            metals: nil, predicted: nil, verdict: { _ in nil }, palette: { _ in nil }
        )
        let asked = echo.upcoming(after: [DrapingChoice(roundID: "b", chosenColorID: "b1")], shown: [Fixture.opener, Fixture.a, Fixture.b])
        #expect(asked?.id == "a=skip,b=b1")
        #expect(DrapingChoice.skipped(roundID: "a").isSkipped)
        #expect(!DrapingChoice(roundID: "a", chosenColorID: "a1").isSkipped)
    }

    @Test func theAxesTheirPicksSet() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence)
        Fixture.pick(&sequence, "a2")
        Fixture.advance(&sequence)
        Fixture.advance(&sequence, skipping: true)
        #expect(sequence.current?.id == "metals")
        #expect(sequence.comparedAxes == [.warmCool], "a picked warm-or-cool round, a skipped soft-or-bright one")
        Fixture.pick(&sequence, "gold")
        #expect(sequence.comparedAxes == [.warmCool], "the metals vote on warm or cool too")
        sequence.back()
        Fixture.pick(&sequence, "b1")
        #expect(sequence.comparedAxes == [.warmCool, .softBright])
    }

    @Test func backKeepsPicksAndChangingOneRebuildsWhatFollows() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence)
        Fixture.pick(&sequence, "a1")
        Fixture.advance(&sequence)
        Fixture.pick(&sequence, "b1")
        Fixture.advance(&sequence)
        #expect(sequence.current?.id == "extra")
        sequence.choose()
        Fixture.advance(&sequence)
        #expect(sequence.stage == .metals)

        let wentBack = [sequence.back(), sequence.back(), sequence.back()]
        #expect(wentBack == [true, true, true])
        #expect(sequence.current?.id == "a")
        #expect(sequence.choice?.id == "a1", "going back keeps the pick")
        // Going forward unchanged keeps the steps after it and their picks.
        Fixture.advance(&sequence)
        #expect(sequence.current?.id == "b")
        #expect(sequence.choice?.id == "b1")
        sequence.back()

        Fixture.pick(&sequence, "a2") // no extra round any more
        Fixture.advance(&sequence)
        #expect(sequence.current?.id == "b", "b still follows, with its pick")
        #expect(sequence.choice?.id == "b1")
        Fixture.advance(&sequence)
        #expect(sequence.stage == .metals, "the extra round and its pick are gone")
        #expect(!sequence.orderedChoices.contains { $0.roundID == "extra" })
        #expect(sequence.steps.map(\.id) == ["opener", "a", "b", "metals"])
    }

    @Test func backFromTheOpenerLeaves() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        let wentBack = sequence.back()
        #expect(!wentBack)
        #expect(sequence.stage == .opener)
    }

    @Test func backFromTheRevealReturnsToTheLastStep() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        while !sequence.isRevealed { Fixture.advance(&sequence, skipping: true) }
        let wentBack = sequence.back()
        #expect(wentBack)
        #expect(sequence.stage == .metals)
    }

    @Test func resumesOnlyTheSameOpener() throws {
        var sequence = DrapingSequence(opener: Fixture.opener)
        Fixture.advance(&sequence)
        Fixture.pick(&sequence, "a2")
        let data = try JSONEncoder().encode(sequence)
        let saved = try JSONDecoder().decode(DrapingSequence.self, from: data)

        let resumed = DrapingSequence(opener: Fixture.opener).resuming(saved)
        #expect(resumed == sequence)
        #expect(resumed.choice?.id == "a2")
        #expect(resumed.top?.id == "a2")

        let otherOpener = Fixture.step("opener", [Fixture.cloth("different", .unflattering)], .overall)
        #expect(DrapingSequence(opener: otherOpener).resuming(saved).stage == .opener)
        #expect(DrapingSequence(opener: Fixture.opener).resuming(nil).index == 0)
    }

    @Test func aPlannerThatKeepsAskingStillEnds() {
        var counter = 0
        let endless: (_ choices: [DrapingChoice], _ shown: [DrapeStep]) -> DrapeStep? = { _, _ in
            counter += 1
            return Fixture.step("r\(counter)", [Fixture.cloth("c\(counter)a"), Fixture.cloth("c\(counter)b")])
        }
        var sequence = DrapingSequence(opener: Fixture.opener)
        var guardrail = 0
        while !sequence.isRevealed && guardrail < 100 {
            sequence.advance(skipping: true, upcoming: endless)
            guardrail += 1
        }
        #expect(sequence.isRevealed)
        #expect(sequence.steps.count == DrapingSequence.stepLimit)
    }

    @Test func aRepeatedRoundCountsAsDecided() {
        var sequence = DrapingSequence(opener: Fixture.opener)
        sequence.advance { _, _ in Fixture.a }
        #expect(sequence.current?.id == "a")
        sequence.advance { _, _ in Fixture.a }
        #expect(sequence.isRevealed)
    }

    @Test func metalsComeOnceAfterTheRounds() {
        let shown = [Fixture.opener, Fixture.a, Fixture.b]
        let picks = [DrapingChoice(roundID: "a", chosenColorID: "a2"), DrapingChoice(roundID: "b", chosenColorID: "b1")]
        #expect(Fixture.script.upcoming(after: picks, shown: shown)?.id == "metals")
        #expect(Fixture.script.upcoming(after: picks, shown: shown + [Fixture.metals]) == nil)
        // A planner's own metal round stands in for the metals step.
        let plannerMetal = Fixture.step("plannerMetal", [Fixture.cloth("m1"), Fixture.cloth("m2")], .metal)
        let script = DrapingScript(
            opener: Fixture.opener, nextRound: { _ in plannerMetal }, metals: Fixture.metals, predicted: Fixture.script.predicted,
            verdict: Fixture.script.verdict, palette: Fixture.script.palette
        )
        #expect(script.upcoming(after: [], shown: [Fixture.opener])?.id == "plannerMetal")
        #expect(script.upcoming(after: [], shown: [Fixture.opener, plannerMetal]) == nil)
    }

    @Test func feedbackComparesThePickWithTheGuess() {
        #expect(Fixture.a.feedback(for: "a1") == .agreed)
        #expect(Fixture.a.feedback(for: "a2") == .leaned)
        #expect(Fixture.a.feedback(for: "a3") == .differed)
        #expect(Fixture.extra.feedback(for: "x1") == .open, "no flattering option: the photo had no guess")
        #expect(Fixture.a.feedback(for: "nope") == nil)
    }
}
