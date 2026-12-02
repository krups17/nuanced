#if DEBUG
import FaceScan
import Foundation

/// Debug-only launch arguments, so the flow can be shown without a camera or a face in the library:
///
///     -NuancedOpenScan YES                      skip the welcome screen
///     -NuancedSamplePhoto /path/photo.jpg       scan this file and open its results
///     -NuancedSampleResult /path/result.json    with the above: show this FaceScan result for the
///                                               photo instead of scanning it
///     -NuancedDemoJourney YES                   with the above: answer the journey with sample
///                                               answers and open the portrait
///     -NuancedResetProfile YES                  delete the saved profile first, as a new person
///     -NuancedDemoSeason YES                    give the saved profile (or the demo journey) a sample
///                                               draping result, until draping is in the app
///
/// Scanning can't run in the Simulator (see `ScanFailure.needsDevice`), so Simulator demos pair a
/// photo with the result FaceScan's CLI measured on the Mac: `facescan photo.jpg --json`.
/// The Simulator can read files from the Mac, so paths can point into the repo.
enum DebugLaunch {
    static func apply(to model: AppModel) async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "NuancedResetProfile") { model.deleteProfile() }
        if defaults.bool(forKey: "NuancedDemoSeason"), model.profile != nil { model.saveColourAnalysis(demoSeason) }
        startScan(model, defaults)
        if defaults.bool(forKey: "NuancedDemoJourney") { await demoJourney(model) }
    }

    /// Waits up to ten seconds for the sample's results, then fills in answers a person might give.
    private static func demoJourney(_ model: AppModel) async {
        var waited = 0
        while model.latestOutcome == nil {
            guard waited < 100, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            waited += 1
        }
        model.startJourney()
        guard let journey = model.journey else { return }
        journey.confirmDepth(.asSeen)
        while !journey.state.steps.isFinished { journey.answerNoticed(agrees: true) }
        for id in ["underEyes.deeper", "chip.blush"] {
            if let option = JourneyState.option(id: id) { journey.toggle(option) }
        }
        journey.state.ownWords = "Shades that look right in the tube go ashy on me."
        if UserDefaults.standard.bool(forKey: "NuancedDemoSeason") { journey.colourAnalysis = demoSeason }
        model.path = [.scan, .results, .profile, .noticed, .touch, .ownWords, .portrait]
    }

    /// A made-up draping result for layout checks: not computed from anyone's drapes.
    private static var demoSeason: ColourAnalysisRecord {
        ColourAnalysisRecord(
            date: .now, seasonName: "Soft Autumn", season: "softAutumn", runnerUpName: "Warm Autumn", metalName: "Gold",
            palette: [
                PaletteSwatch(name: "camel", hex: "#B08A63", role: .neutral),
                PaletteSwatch(name: "warm taupe", hex: "#8C7A6B", role: .neutral),
                PaletteSwatch(name: "sage", hex: "#8F9E7E", role: .main),
                PaletteSwatch(name: "soft teal", hex: "#4F7F7A", role: .main),
                PaletteSwatch(name: "terracotta", hex: "#B5654A", role: .main),
                PaletteSwatch(name: "muted olive", hex: "#6F6B3E", role: .accent),
                PaletteSwatch(name: "rosewood", hex: "#9A5A55", role: .lip),
                PaletteSwatch(name: "soft peach", hex: "#D99A7E", role: .blush),
                PaletteSwatch(name: "icy pink", hex: "#F2C6DA", role: .avoid),
            ]
        )
    }

    private static func startScan(_ model: AppModel, _ defaults: UserDefaults) {
        if let photoPath = defaults.string(forKey: "NuancedSamplePhoto") {
            model.begin()
            let load: @Sendable () async throws -> Data = { try Data(contentsOf: URL(filePath: photoPath)) }
            if let resultPath = defaults.string(forKey: "NuancedSampleResult") {
                model.scan(load) { _ in
                    try JSONDecoder().decode(FaceScanResult.self, from: Data(contentsOf: URL(filePath: resultPath)))
                }
            } else {
                model.scan(load)
            }
        } else if defaults.bool(forKey: "NuancedOpenScan") {
            model.begin()
        }
    }
}
#endif
