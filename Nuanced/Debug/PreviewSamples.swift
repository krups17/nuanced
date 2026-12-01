#if DEBUG
import CoreGraphics
import FaceScan
import Foundation

/// A real scan for SwiftUI previews. `FaceScanResult` has no public initialiser, so it is decoded
/// from `Preview Content/SampleScan.json` (the scan of FaceScan's `portrait-1.jpg` fixture).
enum PreviewSamples {
    static let outcome: ScanOutcome? = {
        guard let url = Bundle.main.url(forResource: "SampleScan", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let result = try? JSONDecoder().decode(FaceScanResult.self, from: data),
              let image = photo(width: result.imageWidth, height: result.imageHeight)
        else { return nil }
        return ScanOutcome(image: image, result: result)
    }()

    /// The fixture photo, read from the repo so it isn't bundled; plain grey if it can't be read.
    private static func photo(width: Int, height: Int) -> CGImage? {
        let fixture = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Packages/FaceScan/Tests/FaceScanTests/Fixtures/portrait-1.jpg")
        if let data = try? Data(contentsOf: fixture), let image = try? PhotoLoader.decode(data) {
            return image
        }
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )
        context?.setFillColor(gray: 0.6, alpha: 1)
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
#endif
