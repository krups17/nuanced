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

print("\(inputURL.lastPathComponent): \(result.imageWidth) x \(result.imageHeight) px, pupils \(Int(result.face.interPupilDistance.rounded())) px apart")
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
print("Quality issues: " + (result.issues.isEmpty ? "none" : result.issues.map(\.rawValue).joined(separator: ", ")))
print("Colour values are CIELAB (D65); hex is sRGB.")
