import Foundation

/// Where they are in the draping and what they've chosen: the opener, then rounds until the season is
/// decided, then the metals, then the reveal. Pure and `Codable`, so it can be tested, saved and resumed.
///
/// The rounds aren't known up front: after each step the planner is asked what comes next, given the
/// picks so far. Going back and changing a pick can change what follows; the steps after it are then
/// dropped, with their picks, and asked for again.
///
/// Each step is a stack of drapes. Lifting takes the top one off to show the next; putting back lays
/// the last lifted one on again. The opener is shown once, top to bottom; rounds and metals go round
/// and round, so they can keep comparing.
///
/// A round's drapes are stacked in an order shuffled for this session (the same every time that round
/// is shown, and after resuming), never the planner's: it lists its expected best last and some answers
/// (light before deep) first, so always taking the top drape would steer everyone to the same season.
nonisolated struct DrapingSequence: Codable, Equatable, Sendable {
    enum Stage: Equatable, Sendable {
        case opener
        /// `answered` is how many rounds came before this one.
        case round(answered: Int)
        case metals
        case reveal
    }

    /// A planner that keeps asking would never end; past this many steps the season counts as decided.
    static let stepLimit = 16

    /// The steps shown so far, the opener first.
    private(set) var steps: [DrapeStep]
    /// Index into `steps`; `steps.count` is the reveal.
    private(set) var index = 0
    /// How many drapes have been lifted in each step, by step id. Kept when they move between steps.
    private(set) var lifted: [String: Int] = [:]
    /// Their pick per step id.
    private(set) var choices: [String: String] = [:]
    /// Steps they skipped without choosing.
    private(set) var skipped: Set<String> = []
    /// Seeds this session's stacking order.
    let seed: UInt64

    init(opener: DrapeStep, seed: UInt64 = .random(in: .min ... .max)) {
        steps = [opener]
        self.seed = seed
    }

    var stage: Stage {
        guard let step = current else { return .reveal }
        if index == 0 { return .opener }
        if step.isMetal { return .metals }
        return .round(answered: steps[1..<index].filter { !$0.isMetal }.count)
    }

    var current: DrapeStep? { steps.indices.contains(index) ? steps[index] : nil }
    var isRevealed: Bool { current == nil }
    private var asksChoice: Bool { index > 0 && current != nil }

    private var liftedCount: Int { current.map { lifted[$0.id] ?? 0 } ?? 0 }

    /// The current step's drapes in their stack order.
    private var order: [DrapeCloth] {
        guard let step = current else { return [] }
        return index == 0 ? step.openerStack : step.cloths
    }

    /// The current stack, top first. Rounds wrap around, so every drape is always somewhere in it.
    var stack: [DrapeCloth] {
        let order = order
        guard !order.isEmpty else { return [] }
        if asksChoice {
            return (0..<order.count).map { order[(liftedCount + $0) % order.count] }
        }
        return Array(order[min(liftedCount, order.count - 1)...])
    }

    var top: DrapeCloth? { stack.first }

    /// The top drape's 1-based place in its step, for VoiceOver's "2 of 3".
    var topPosition: Int {
        let count = order.count
        guard count > 0 else { return 0 }
        return asksChoice ? liftedCount % count + 1 : min(liftedCount, count - 1) + 1
    }

    var canLift: Bool {
        let count = order.count
        return asksChoice ? count > 1 : liftedCount < count - 1
    }

    var canPutBack: Bool { liftedCount > 0 }

    /// The opener has been shown to the end.
    var openerFinished: Bool { stage == .opener && !canLift }

    /// Their pick in the current step.
    var choice: DrapeCloth? {
        guard let step = current, let id = choices[step.id] else { return nil }
        return step.cloths.first { $0.id == id }
    }

    /// Every pick, in step order.
    var orderedChoices: [DrapingChoice] {
        steps.compactMap { step in choices[step.id].map { DrapingChoice(roundID: step.id, chosenColorID: $0) } }
    }

    /// The season axes their own picks set; the photo fills in the others.
    var comparedAxes: Set<SeasonAxis> {
        Set(steps.compactMap { choices[$0.id] == nil ? nil : $0.dimension.axis })
    }


    /// Takes the top drape off. - Returns: Whether one was lifted.
    @discardableResult
    mutating func lift() -> Bool {
        guard canLift, let step = current else { return false }
        lifted[step.id, default: 0] += 1
        return true
    }

    /// Lays the last lifted drape back on top. - Returns: Whether one was put back.
    @discardableResult
    mutating func putBack() -> Bool {
        guard canPutBack, let step = current else { return false }
        lifted[step.id, default: 0] -= 1
        return true
    }

    /// Picks the drape on top. Choosing again replaces the earlier pick.
    /// - Returns: The chosen drape, or `nil` when this step doesn't ask.
    @discardableResult
    mutating func choose() -> DrapeCloth? {
        guard asksChoice, let step = current, let top else { return nil }
        choices[step.id] = top.id
        skipped.remove(step.id)
        return top
    }

    /// On to what comes next. A question left unanswered counts as skipped; `skipping` also drops any
    /// earlier pick for it.
    /// - Parameter upcoming: The next step for the picks so far (after this step's are settled) and the
    ///   steps up to here, or `nil` when the season is decided.
    mutating func advance(skipping: Bool = false, upcoming: (_ choices: [DrapingChoice], _ shown: [DrapeStep]) -> DrapeStep?) {
        guard let step = current else { return }
        if asksChoice {
            if skipping { choices[step.id] = nil }
            if choices[step.id] == nil { skipped.insert(step.id) }
        }
        let shown = Array(steps.prefix(index + 1))
        var next = shown.count < Self.stepLimit ? upcoming(Self.choices(in: shown, choices), shown).map(arranged) : nil
        // A step that was already shown before here would loop; treat it as decided.
        if let candidate = next, shown.contains(where: { $0.id == candidate.id }) { next = nil }

        let nextIndex = index + 1
        if let next, steps.indices.contains(nextIndex), steps[nextIndex] == next {
            index = nextIndex
            return
        }
        drop(from: nextIndex)
        if let next { steps.append(next) }
        index = nextIndex
    }

    /// The step before. - Returns: `false` at the opener, where back leaves the draping.
    @discardableResult
    mutating func back() -> Bool {
        guard index > 0 else { return false }
        index = min(index, steps.count) - 1
        return true
    }

    /// `saved` when it began with the same opener, otherwise this fresh sequence.
    func resuming(_ saved: DrapingSequence?) -> DrapingSequence {
        guard let saved, saved.steps.first == steps.first else { return self }
        var resumed = saved
        resumed.index = min(max(saved.index, 0), saved.steps.count)
        return resumed
    }

    private mutating func drop(from start: Int) {
        guard start < steps.count else { return }
        for step in steps[start...] {
            choices[step.id] = nil
            lifted[step.id] = nil
            skipped.remove(step.id)
        }
        steps.removeSubrange(start...)
    }

    private static func choices(in steps: [DrapeStep], _ choices: [String: String]) -> [DrapingChoice] {
        steps.compactMap { step in choices[step.id].map { DrapingChoice(roundID: step.id, chosenColorID: $0) } }
    }

    /// `step` with its drapes in this session's order for it: a Fisher-Yates shuffle driven by the
    /// session seed and the step's id, written out here so the order can't change with the Swift version.
    func arranged(_ step: DrapeStep) -> DrapeStep {
        var state = seed ^ step.id.utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        func next() -> UInt64 {
            // SplitMix64.
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        var cloths = step.cloths
        for i in stride(from: cloths.count - 1, to: 0, by: -1) {
            cloths.swapAt(i, Int(next() % UInt64(i + 1)))
        }
        return DrapeStep(id: step.id, question: step.question, teaches: step.teaches, cloths: cloths, dimension: step.dimension)
    }
}
