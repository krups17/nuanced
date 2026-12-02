import CoreGraphics
import FaceScan
import Foundation
import ImageIO
import UniformTypeIdentifiers

let usage = "usage: facescan <image> [--annotate <out.png>] [--json]"

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

var arguments = Array(CommandLine.arguments.dropFirst())
var inputPath: String?
var annotatePath: String?
var printJSON = false
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    switch argument {
    case "--json": printJSON = true
    case "--annotate":
        guard !arguments.isEmpty else { fail(usage, code: 2) }
        annotatePath = arguments.removeFirst()
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        guard inputPath == nil, !argument.hasPrefix("--") else { fail(usage, code: 2) }
        inputPath = argument
    }
}
guard let inputPath else { fail(usage, code: 2) }

let inputURL = URL(fileURLWithPath: inputPath)
guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
else { fail("facescan: can't read an image from \(inputPath)") }
let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up

let result: FaceScanResult
do {
    result = try FaceScanner().scan(image, orientation: orientation)
} catch FaceScanError.noFaceFound {
    fail("facescan: no face found in \(inputPath)")
} catch {
    fail("facescan: \(error)")
}

if let annotatePath {
    do {
        let annotated = try FaceScanAnnotator.annotate(image, orientation: orientation, result: result)
        let url = URL(fileURLWithPath: annotatePath)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            fail("facescan: can't write \(annotatePath)")
        }
        CGImageDestinationAddImage(destination, annotated, nil)
        guard CGImageDestinationFinalize(destination) else { fail("facescan: can't write \(annotatePath)") }
    } catch {
        fail("facescan: annotating failed: \(error)")
    }
}

if printJSON {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
        print(String(decoding: try encoder.encode(result), as: UTF8.self))
    } catch {
        fail("facescan: can't encode the result: \(error)")
    }
    exit(0)
}

func line(_ title: String, _ reading: ColorReading?, note: String = "") -> String {
    let label = title.padding(toLength: 14, withPad: " ", startingAt: 0)
    guard let r = reading else { return "\(label)not measured" }
    return label + String(format: "%@  L* %5.1f  a* %5.1f  b* %5.1f  (%d px, spread %.1f)",
                          r.hex, r.lab.l, r.lab.a, r.lab.b, r.sampleCount, r.spread) + note
}

func ratio(_ value: Double?) -> String { value.map { String(format: "x%.2f", $0) } ?? "n/a" }

func printPigmentation(_ pigmentation: PigmentationReading?) {
    guard let pigmentation else {
        print("Deeper areas: not assessed (no skin reading)")
        return
    }
    print("Deeper areas")
    let areas: [(PigmentationArea, String, [RegionKind])] = [
        (.underEyes, "under-eyes", [.leftUnderEye, .rightUnderEye]),
        (.aroundMouth, "around mouth", [.aboveLip, .leftMouthCorner, .rightMouthCorner, .belowLip]),
    ]
    for (area, title, kinds) in areas {
        let label = "  " + title.padding(toLength: 14, withPad: " ", startingAt: 0)
        let finding = pigmentation.findings.first { $0.area == area }
        if let finding {
            print(label + "reported, " + (finding.lean.map { "leans \($0.rawValue), " } ?? "")
                + "confidence \(finding.confidence.rawValue) (\(ratio(finding.depthRatio)))")
        } else {
            print(label + "not reported")
        }
        let sites = finding?.sites ?? pigmentation.notReported.filter { kinds.contains($0.region) }
        for site in sites {
            var text = "    " + site.region.rawValue.padding(toLength: 17, withPad: " ", startingAt: 0)
            text += site.reading.map {
                String(format: "%@  L* %5.1f  a* %5.1f  b* %5.1f  (%d px, spread %.1f)", $0.hex, $0.lab.l, $0.lab.a, $0.lab.b, $0.sampleCount, $0.spread)
            } ?? "not measured"
            if let d = site.difference {
                let against = site.referenceRegions.count == 1 ? site.referenceRegions[0].rawValue : "cheeks"
                text += String(format: "  %@ vs %@", ratio(d.depthRatio), against)
                if let far = d.farDepthRatio { text += ", far \(ratio(far))" }
                if let half = site.farHalfDepthRatio { text += ", far half \(ratio(half))" }
                if let lower = site.lowerCheekDepthRatio { text += ", lower cheeks \(ratio(lower))" }
                text += String(format: ", shift red %+.3f yellow %+.3f", d.rednessShift, d.yellownessShift)
                if let residual = site.shadingResidual { text += String(format: ", beyond shading %.3f", residual) }
            }
            if !site.withheld.isEmpty { text += "  [" + site.withheld.map(\.rawValue).joined(separator: ", ") + "]" }
            print(text)
        }
    }
    let light = pigmentation.lighting
    print("  light: cheeks \(ratio(light.cheekLuminanceRatio)), forehead/cheeks \(ratio(light.foreheadToCheekLuminanceRatio)), "
          + "cheek top/bottom \(ratio(light.cheekTopToBottomLuminanceRatio))")
    func slope(_ s: PigmentationShadingSlope?) -> String {
        s.map { String(format: "red %+.3f yellow %+.3f per ln (over x%.2f)", $0.rednessPerLogRatio, $0.yellownessPerLogRatio, $0.luminanceRatio) }
            ?? "n/a"
    }
    print("  shading: cheek to cheek \(slope(light.cheekShadingSlope)); within cheeks \(slope(light.cheekPixelShadingSlope))")
}

print("\(inputURL.lastPathComponent):\(result.imageWidth) x \(result.imageHeight) px, pupils \(Int(result.face.interPupilDistance.rounded())) px apart")
print(line("Skin", result.skin?.combined))
for region in result.skin?.regions ?? [] {
    print(line("  " + region.region.rawValue, region.reading, note: region.isIncluded ? "" : "  dropped: disagrees with other regions"))
}
print(line("Upper lip", result.lips?.upper))
print(line("Lower lip", result.lips?.lower))
if let lips = result.lips {
    let d = lips.difference
    print(String(format: "  two-tone: %@ (upper darker by %.1f L*, hue shift %+.1f°, redness drop %+.3f)",
                 lips.isTwoTone ? "yes" : "no", d.lightness, d.hueShift, d.rednessDrop))
}
print(line("Iris", result.eyes?.iris))
print(line("Eye white", result.eyeWhite))
print(line("Hair", result.hair?.color, note: result.hair.map { $0.source == .estimate ? "  (estimate)" : "  (from mask)" } ?? ""))
printPigmentation(result.pigmentation)
print("Quality issues: " + (result.issues.isEmpty ? "none" : result.issues.map(\.rawValue).joined(separator: ", ")))
print("Colour values are CIELAB (D65); hex is sRGB.")
