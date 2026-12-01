#if DEBUG
import FaceScan
import Foundation

/// Debug-only launch arguments, so the flow can be shown without a camera or a face in the library:
///
///     -NuancedOpenScan YES                      skip the welcome screen
///     -NuancedSamplePhoto /path/photo.jpg       scan this file and open its results
///     -NuancedSampleResult /path/result.json    with the above: show this FaceScan result for the
///                                               photo instead of scanning it
///
/// Scanning can't run in the Simulator (see `ScanFailure.needsDevice`), so Simulator demos pair a
/// photo with the result FaceScan's CLI measured on the Mac: `facescan photo.jpg --json`.
/// The Simulator can read files from the Mac, so paths can point into the repo.
enum DebugLaunch {
    static func apply(to model: AppModel) {
        let defaults = UserDefaults.standard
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
