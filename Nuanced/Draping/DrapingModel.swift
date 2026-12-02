import Accessibility
import FaceScan
import os
import SwiftUI

/// The stack as drawn at one moment.
struct DrapeStackFrame {
    struct Layer: Identifiable {
        let cloth: DrapeCloth
        /// 0 on top; fractional while the stack settles.
        let depth: CGFloat
        let opacity: CGFloat

        var id: String { cloth.id }
    }

    enum Top: Equatable {
        case resting
        case peel(ClothPull)
        /// Reduce Motion: sliding and fading away, 0 resting to 1 gone.
        case fade(ClothSide, CGFloat)
    }

    /// Top first.
    var layers: [Layer]
    var top: Top
    /// How far the stack still is from lying in place as a new step starts: 1 away, 0 laid.
    var layOn: CGFloat
}

/// Runs one draping: the sequence, how the stack moves, the guided opener and what's said.
@Observable
final class DrapingModel {
    let script: DrapingScript
    let photo: CGImage
    let scan: FaceScanResult
    let anchors: DrapeAnchors
    private(set) var sequence: DrapingSequence

    /// Set by the stage once it knows its size; movements are built from it.
    var layout: DrapeLayout?
    var reduceMotion = false
    /// With VoiceOver the app never flips on its own: they move at their own pace.
    var voiceOver = false

    private(set) var drag: ClothPull?
    private(set) var motion: ClothMotion?
    private(set) var settle: StackSettle?
    private(set) var layOnStart: Date?
    /// When the latest sparkle moment started.
    private(set) var delightStart: Date?
    /// What's said now: the opener's lines, a reveal, or how their pick compares with the photo.
    private(set) var line: String?
    private(set) var openerHandedOver = false
    // Haptic triggers.
    private(set) var flips = 0
    private(set) var delights = 0
    private(set) var picks = 0

    @ObservationIgnored private var departures: [String: [ClothSide]] = [:]
    @ObservationIgnored private var choreography: Task<Void, Never>?
    @ObservationIgnored private var cleanup: Task<Void, Never>?
    @ObservationIgnored private var delightCount = 0
    @ObservationIgnored private var started = false
    @ObservationIgnored private var cachedResult: (choices: [DrapingChoice], result: DrapingResult?)?

    init(script: DrapingScript, photo: CGImage, scan: FaceScanResult) {
        self.script = script
        self.photo = photo
        self.scan = scan
        anchors = DrapeAnchors(result: scan)
        sequence = DrapingSequence(opener: script.opener)
    }

    /// Picks up a draping left part-way, if it was for this scan and the same opener. Only before `start()`.
    func resume(_ saved: DrapingProgress?) {
        guard !started, let saved, saved.scanKey == DrapingProgress.key(for: scan) else { return }
        sequence = DrapingSequence(opener: script.opener).resuming(saved.sequence)
        // Part-way through the opener, they take it from there rather than replaying the guided flips.
        openerHandedOver = sequence.stage != .opener || sequence.canPutBack
    }

    // MARK: - What's showing

    var step: DrapeStep? { sequence.current }
    var topCloth: DrapeCloth? { sequence.top }

    var feedback: GuessFeedback? {
        guard let step, let choice = sequence.choice else { return nil }
        return step.feedback(for: choice.id)
    }

    /// Their season, palette and picks. Only meaningful at the reveal; `nil` when there's no season to
    /// name, and then nothing is handed back to save.
    var result: DrapingResult? {
        let choices = sequence.orderedChoices
        if let cachedResult, cachedResult.choices == choices { return cachedResult.result }
        var result: DrapingResult?
        if let verdict = script.verdict(choices), let palette = script.palette(choices) {
            result = DrapingResult(verdict: verdict, palette: palette, choices: choices)
        }
        cachedResult = (choices, result)
        return result
    }

    var progress: DrapingProgress { DrapingProgress(scanKey: DrapingProgress.key(for: scan), sequence: sequence) }

    /// Whether the stage needs redrawing every frame.
    var isMoving: Bool { drag != nil || motion != nil || settle != nil || layOnStart != nil || delightStart != nil }

    func frame(at date: Date) -> DrapeStackFrame {
        let remaining = settle?.remaining(at: date) ?? 0
        let shift = settle?.shift ?? 0
        let returning = motion.map { !$0.endsLifted } ?? false
        var layers: [DrapeStackFrame.Layer] = []
        for (k, cloth) in sequence.stack.prefix(5).enumerated() {
            // A drape being laid back on comes in on top; the rest settle one place deeper.
            let depth = k == 0 && (returning || shift < 0) ? 0 : max(CGFloat(k) + remaining, 0)
            let opacity = min(max(4 - depth, 0), 1)
            if opacity > 0 { layers.append(.init(cloth: cloth, depth: depth, opacity: opacity)) }
        }
        var top = DrapeStackFrame.Top.resting
        if let drag {
            top = .peel(drag)
        } else if let motion {
            if let offset = motion.offset(at: date) {
                top = .peel(ClothPull(side: motion.side, offset: offset).clamped(unit: layout?.unit ?? 100))
            } else if let fade = motion.fade(at: date) {
                top = .fade(motion.side, fade)
            }
        }
        let layOn = layOnStart.map { 1 - ClothMotion.ease(min(max(CGFloat(date.timeIntervalSince($0) / Self.layOnDuration), 0), 1), .easeOut) } ?? 0
        return DrapeStackFrame(layers: layers, top: top, layOn: layOn)
    }

    static let layOnDuration: TimeInterval = 0.7

    // MARK: - Flow

    func start() {
        guard !started else { return }
        started = true
        layStack()
        // The guided opener only ever starts from the top of the stack; coming back part-way, they lead.
        if sequence.stage == .opener && !openerHandedOver && !sequence.canPutBack {
            runOpener()
        } else {
            if sequence.stage == .opener { openerHandedOver = true }
            announceStep()
        }
    }

    func stop() {
        choreography?.cancel()
        cleanup?.cancel()
        // A drag still held when the screen goes would otherwise keep the cloth half-turned.
        drag = nil
        started = false
    }

    /// The analyst's hands: the clashing drape held for a beat, then flipped away to the ones that
    /// suit, one by one, before handing over.
    private func runOpener() {
        choreography?.cancel()
        let clash = topCloth
        choreography = Task { [weak self] in
            guard let self else { return }
            say(DrapingCopy.openerIntro)
            guard await pause(2.2) else { return }
            // The fallback is only ever said about a drape the plan marked as clashing.
            let firstLine: String? = clash.flatMap { cloth in
                if cloth.guess == .unflattering { return cloth.why.isEmpty ? DrapingCopy.clashFallback : cloth.why }
                return cloth.why.isEmpty ? nil : cloth.why
            }
            if voiceOver {
                say([firstLine, DrapingCopy.voiceOverHandOver].compactMap { $0 }.joined(separator: " "))
                openerHandedOver = true
                return
            }
            if let firstLine { say(firstLine) }
            guard await pause(3.2) else { return }
            var flipped = 0
            while sequence.canLift && flipped < 3 {
                guard let task = lift(byHand: true) else { break }
                await task.value
                flipped += 1
                guard await pause(2.6) else { return }
            }
            handOver()
        }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }

    private func handOver() {
        guard !openerHandedOver else { return }
        openerHandedOver = true
        say(DrapingCopy.handOver, announce: false)
    }

    /// They've taken over: stop the guided flips.
    private func interrupt() {
        guard sequence.stage == .opener, !openerHandedOver else { return }
        choreography?.cancel()
        openerHandedOver = true
    }

    // MARK: - Flipping

    /// Tap, button or VoiceOver: flips the top drape away.
    func flip() {
        interrupt()
        lift(byHand: false)
    }

    @discardableResult
    private func lift(byHand: Bool) -> Task<Void, Never>? {
        guard motion == nil, drag == nil, sequence.canLift, let layout else { return nil }
        let side = ClothSide.trailing
        let motion = reduceMotion
            ? ClothMotion.fade(side, away: true, start: .now)
            : ClothMotion.handLift(side, layout: layout, start: .now, duration: byHand ? 0.95 : 0.6)
        return run(motion) { [weak self] in self?.commitLift(side) }
    }

    private func commitLift(_ side: ClothSide) {
        guard let id = sequence.current?.id, sequence.lift() else { return }
        departures[id, default: []].append(side)
        settleStack(shift: 1)
        flips += 1
        landed()
    }

    /// "Put that one back on": the last lifted drape comes back from the side it left by.
    func putBack() {
        interrupt()
        guard motion == nil, drag == nil, let id = sequence.current?.id, let layout, sequence.putBack() else { return }
        let side = departures[id]?.popLast() ?? .trailing
        settleStack(shift: -1)
        flips += 1
        let motion = reduceMotion
            ? ClothMotion.fade(side, away: false, start: .now)
            : ClothMotion.layBack(side, layout: layout, start: .now)
        run(motion) {}
        announceTop()
    }

    func dragChanged(_ translation: CGSize) {
        guard motion == nil, sequence.top != nil, let layout else { return }
        interrupt()
        guard !reduceMotion else { return }
        let side = drag?.side ?? (translation.width < 0 ? .trailing : .leading)
        // A drape that can't be lifted (the opener's last) only gives a little.
        let give: CGFloat = sequence.canLift ? 1 : 0.25
        drag = ClothPull(side: side, offset: CGVector(dx: translation.width * give, dy: translation.height * give)).clamped(unit: layout.unit)
    }

    func dragEnded(translation: CGSize, predicted: CGSize, velocity: CGSize) {
        guard let layout else { drag = nil; return }
        if reduceMotion {
            if abs(translation.width) > 40 { lift(byHand: false) }
            return
        }
        guard let pull = drag else { return }
        drag = nil
        let lifts = sequence.canLift && ClothMotion.shouldLift(
            pull, predictedEnd: CGVector(dx: predicted.width, dy: predicted.height), viewWidth: layout.viewSize.width
        )
        let motion = ClothMotion.release(
            pull, velocity: CGVector(dx: velocity.width, dy: velocity.height), lifts: lifts, layout: layout, start: .now
        )
        run(motion) { [weak self] in
            if lifts { self?.commitLift(pull.side) }
        }
    }

    /// A drag that stopped without being let go: the system took the touch (an alert, a call, Control
    /// Center) or the app left the foreground. The cloth lies back down, so the controls work again.
    func dragCancelled() {
        guard let pull = drag else { return }
        drag = nil
        guard let layout else { return }
        run(ClothMotion.release(pull, velocity: .zero, lifts: false, layout: layout, start: .now)) {}
    }

    /// Plays `motion`, then runs `completion` if it wasn't replaced in the meantime.
    @discardableResult
    private func run(_ motion: ClothMotion, then completion: @escaping () -> Void) -> Task<Void, Never> {
        self.motion = motion
        return Task { [weak self] in
            try? await Task.sleep(for: .seconds(motion.duration))
            guard let self, self.motion == motion else { return }
            self.motion = nil
            completion()
        }
    }

    private func settleStack(shift: CGFloat) {
        settle = reduceMotion ? nil : StackSettle(start: .now, shift: shift)
        scheduleCleanup()
    }

    private func layStack() {
        layOnStart = .now
        scheduleCleanup()
    }

    /// Stops per-frame redrawing once settling, laying on and sparkles are over.
    private func scheduleCleanup() {
        cleanup?.cancel()
        cleanup = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(StackSettle.duration, Self.layOnDuration, DelightTiming.duration) + 0.05))
            guard !Task.isCancelled, let self else { return }
            settle = nil
            layOnStart = nil
            delightStart = nil
        }
    }

    /// A drape has just landed on top.
    private func landed() {
        guard let cloth = topCloth else { return }
        if sequence.stage == .opener && cloth.guess == .flattering {
            let delight = DrapingCopy.delight(delightCount)
            delightCount += 1
            celebrate()
            say("\(delight) \(cloth.why)", announce: false)
            announce("\(DrapingCopy.spoken(cloth.swatch)). \(delight) \(cloth.why)")
        } else {
            announceTop()
        }
    }

    private func celebrate() {
        delights += 1
        delightStart = .now
        scheduleCleanup()
    }

    // MARK: - Choosing and moving between steps

    func choose() {
        interrupt()
        guard motion == nil, let step, let cloth = sequence.choose(), let feedback = step.feedback(for: cloth.id) else { return }
        picks += 1
        let feedbackLine = DrapingCopy.feedback(feedback)
        if step.isMetal {
            celebrate()
            say("\(DrapingCopy.metalReveal(cloth.swatch.name)) \(feedbackLine)")
        } else {
            say(feedbackLine)
        }
    }

    func next() {
        stopForStepChange()
        sequence.advance { script.upcoming(after: $0, shown: $1) }
        enterStep()
    }

    func skip() {
        stopForStepChange()
        sequence.advance(skipping: true) { script.upcoming(after: $0, shown: $1) }
        enterStep()
    }

    /// - Returns: `false` at the opener, where back leaves the draping.
    func back() -> Bool {
        stopForStepChange()
        guard sequence.back() else { return false }
        enterStep()
        return true
    }

    /// From a reveal with no season: the rounds again from the first, every pick and skip cleared. The
    /// opener has been seen, so it isn't shown again.
    func drapeAgain() {
        stopForStepChange()
        openerHandedOver = true
        departures = [:]
        sequence = DrapingSequence(opener: script.opener, seed: sequence.seed)
        sequence.advance { script.upcoming(after: $0, shown: $1) }
        enterStep()
    }

    private func stopForStepChange() {
        choreography?.cancel()
        if sequence.stage == .opener { openerHandedOver = true }
        drag = nil
        motion = nil
    }

    private func enterStep() {
        line = nil
        if !sequence.isRevealed { layStack() }
        announceStep()
    }

    // MARK: - Speech

    private func say(_ text: String, announce: Bool = true) {
        line = text
        if announce { self.announce(text) }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    private func announceTop() {
        guard let cloth = topCloth else { return }
        announce(DrapingCopy.spoken(cloth.swatch))
    }

    private func announceStep() {
        guard let step, let cloth = topCloth else { return }
        switch sequence.stage {
        case .reveal:
            break
        case .opener:
            announce("\(DrapingCopy.openerEyebrow). \(DrapingCopy.spoken(cloth.swatch))")
        case .round:
            announce("\(DrapingCopy.title(step.dimension)). \(DrapingCopy.roundQuestion) \(DrapingCopy.spoken(cloth.swatch))")
        case .metals:
            announce("\(DrapingCopy.metalQuestion) \(DrapingCopy.spoken(cloth.swatch))")
        }
    }
}

/// A draping in progress, for resuming. Only used with the same scan.
nonisolated struct DrapingProgress: Codable, Equatable, Sendable {
    let scanKey: String
    let sequence: DrapingSequence

    /// Tells scans apart without keeping anything identifying: image size, measured skin and face scale.
    static func key(for scan: FaceScanResult) -> String {
        "\(scan.imageWidth)x\(scan.imageHeight)-\(scan.skin?.combined.hex ?? "none")-\(Int((scan.face.interPupilDistance * 10).rounded()))"
    }
}

/// Everything the draping keeps on the phone: one draping in progress (its steps, picks and the scan
/// key above, which holds the measured skin colour; never the photo), so leaving part-way and coming
/// back resumes it. It lives in Application Support/Draping, a folder left out of iCloud and computer
/// backups, and is cleared when they finish and by `deleteEverything()`.
nonisolated struct DrapingProgressStore {
    let directory: URL
    /// Where earlier versions kept the progress. Anything left there is removed whenever this store is
    /// used, so it never lingers in the backed-up preferences.
    let legacyDefaults: UserDefaults?
    static let legacyKey = "nuanced.draping.progress"

    var fileURL: URL { directory.appending(path: "progress.json") }

    static var standard: DrapingProgressStore {
        DrapingProgressStore(
            directory: URL.applicationSupportDirectory.appending(path: "Draping", directoryHint: .isDirectory),
            legacyDefaults: .standard
        )
    }

    /// Deletes everything the draping keeps. Call it when the person deletes their profile.
    static func deleteEverything() {
        standard.clear()
    }

    /// `nil` when nothing is kept or it can't be read (an older format), which simply starts afresh.
    func load() -> DrapingProgress? {
        removeLegacy()
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(DrapingProgress.self, from: data)
    }

    func save(_ progress: DrapingProgress) {
        removeLegacy()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // Set on every save: clearing removes the folder, and the setting with it.
            var folder = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try JSONEncoder().encode(progress).write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            drapingLogger.error("Draping progress wasn't kept: \(String(describing: error), privacy: .public)")
        }
    }

    func clear() {
        removeLegacy()
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            drapingLogger.error("Draping progress wasn't cleared: \(String(describing: error), privacy: .public)")
        }
    }

    private func removeLegacy() {
        legacyDefaults?.removeObject(forKey: Self.legacyKey)
    }
}

private nonisolated let drapingLogger = Logger(subsystem: AppInfo.subsystem, category: "draping")

/// How long a sparkle moment lasts.
nonisolated enum DelightTiming {
    static let duration: TimeInterval = 1.8
}
