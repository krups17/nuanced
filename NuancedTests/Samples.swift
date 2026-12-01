import CoreGraphics
import FaceScan
import Foundation

/// Real scan results (FaceScan's CLI output for `portrait-1.jpg`, deep skin, and `portrait-6.jpg`,
/// fair skin), editable as JSON because `FaceScanResult` has no public initialiser.
enum Samples {
    private final class BundleToken {}

    static func json(_ name: String) throws -> [String: Any] {
        let bundle = Bundle(for: BundleToken.self)
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        guard let dictionary = object as? [String: Any] else { throw CocoaError(.coderReadCorrupt) }
        return dictionary
    }

    static func result(_ name: String = "portrait-1", _ edit: (inout [String: Any]) -> Void = { _ in }) throws -> FaceScanResult {
        var json = try json(name)
        edit(&json)
        return try decode(json)
    }

    static func decode(_ json: [String: Any]) throws -> FaceScanResult {
        try JSONDecoder().decode(FaceScanResult.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// A result whose face (cheeks to chin) fills `box`, for framing checks.
    static func face(in box: CGRect, issues: [QualityIssue] = []) throws -> FaceScanResult {
        try result { json in
            json["issues"] = issues.map(\.rawValue)
            json["regions"] = [
                region(.forehead, [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY)]),
                region(.chin, [CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)]),
            ]
        }
    }

    static func region(_ kind: RegionKind, _ points: [CGPoint]) -> [String: Any] {
        ["kind": kind.rawValue, "outline": points.map { [$0.x, $0.y] }, "holes": [[[Double]]]()]
    }
}
