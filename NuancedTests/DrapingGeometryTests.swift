import FaceScan
import Foundation
import SwiftUI
import Testing
@testable import Nuanced

struct DrapingGeometryTests {
    private func bounds(_ result: FaceScanResult, _ kind: RegionKind) throws -> CGRect {
        let points = try #require(result.regions.first { $0.kind == kind }?.outline)
        return points.dropFirst().reduce(CGRect(origin: points[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// Measured by eye on the fixture portraits: the jaw's lowest point and the earlobes, in image pixels.
    @Test(arguments: [
        ("portrait-1", 605.0, 265.0, 590.0, 445.0),
        ("portrait-6", 722.0, 200.0, 615.0, 525.0),
    ])
    func anchorsLandOnTheFace(sample: String, chin: Double, leftLobeX: Double, rightLobeX: Double, lobeY: Double) throws {
        let result = try Samples.result(sample)
        let anchors = DrapeAnchors(result: result)
        let unit = anchors.unit
        #expect(!anchors.isDefault)
        #expect(abs(unit - result.face.interPupilDistance) < 0.001)
        #expect(anchors.chinBottom > (try bounds(result, .chin)).maxY, "below FaceScan's chin patch")
        #expect(abs(anchors.chinBottom - chin) < 0.2 * unit)
        #expect(abs(anchors.leftEarlobe.x - leftLobeX) < 0.4 * unit)
        #expect(abs(anchors.rightEarlobe.x - rightLobeX) < 0.4 * unit)
        #expect(abs(anchors.leftEarlobe.y - lobeY) < 0.35 * unit)
        let lips = try bounds(result, .lowerLip)
        #expect(abs(anchors.centerX - lips.midX) < 0.2 * unit)
        #expect(anchors.headTop < (try bounds(result, .forehead)).minY)
        #expect(anchors.faceBox.contains(CGPoint(x: lips.midX, y: lips.midY)))
    }

    @Test func noRegionsFallsBackToACentredDefault() throws {
        let result = try Samples.result { json in
            json["regions"] = [Any]()
            json["face"] = ["interPupilDistance": 0]
        }
        let anchors = DrapeAnchors(result: result)
        #expect(anchors.isDefault)
        #expect(anchors.centerX == CGFloat(result.imageWidth) / 2)
        #expect(anchors.unit > 1)
        #expect(anchors.chinBottom > anchors.headTop)
    }

    @Test func missingChinUsesTheLips() throws {
        let full = DrapeAnchors(result: try Samples.result("portrait-6"))
        let noChin = DrapeAnchors(result: try Samples.result("portrait-6") { json in
            json["regions"] = (json["regions"] as? [[String: Any]] ?? []).filter { $0["kind"] as? String != "chin" }
        })
        #expect(abs(noChin.chinBottom - full.chinBottom) < 0.25 * full.unit)
    }

    private static let phone = CGSize(width: 393, height: 852)
    private static let insets = EdgeInsets(top: 120, leading: 12, bottom: 340, trailing: 12)

    @Test(arguments: ["portrait-1", "portrait-6"])
    func drapeSitsUnderTheChinAndAboveTheControls(sample: String) throws {
        let anchors = DrapeAnchors(result: try Samples.result(sample))
        let layout = DrapeLayout(anchors: anchors, viewSize: Self.phone, insets: Self.insets)
        let neck = layout.neckPoint
        let visibleBottom = Self.phone.height - Self.insets.bottom
        #expect(neck.y > layout.chinY, "tucked just under the chin, not over it")
        #expect(neck.y < visibleBottom, "the neckline shows above the panel")
        #expect(layout.edgeY(at: layout.centerX + 1.75 * layout.unit) < visibleBottom, "shoulders show too")
        // Nowhere across the face does the drape's edge rise above the chin's line by much.
        let face = layout.faceBox
        for x in stride(from: face.minX, through: face.maxX, by: 4) {
            #expect(layout.edgeY(at: x) >= layout.chinY - 0.02 * layout.unit)
        }
        // The head is in view.
        #expect(face.minY >= -0.5 * layout.unit)
        #expect(face.minX >= -0.2 * layout.unit && face.maxX <= Self.phone.width + 0.2 * layout.unit)
        // The edge spans the view and beyond, so the drape fills the width.
        #expect((layout.topEdge.first?.x ?? 0) < 0)
        #expect((layout.topEdge.last?.x ?? 0) > Self.phone.width)
        #expect(layout.outline.contains(CGPoint(x: Self.phone.width / 2, y: Self.phone.height - 10)))
        #expect(!layout.outline.contains(CGPoint(x: layout.centerX, y: layout.chinY - 0.3 * layout.unit)))
    }

    @Test func layoutScalesWithTheScan() throws {
        let anchors = DrapeAnchors(result: try Samples.result("portrait-1"))
        let layout = DrapeLayout(anchors: anchors, viewSize: Self.phone, insets: Self.insets)
        #expect(abs(layout.unit - anchors.unit * layout.scale) < 0.001)
        #expect(abs(layout.chinY - (layout.imageFrame.minY + anchors.chinBottom * layout.scale)) < 0.001)
        #expect(layout.imageFrame.minY <= 0, "no empty band above the photo")
        #expect(layout.corner(.trailing).x == Self.phone.width)
        #expect(layout.corner(.leading).x == 0)
        #expect(layout.corner(.trailing).y == layout.edgeY(at: Self.phone.width))
    }

    /// However tall the panel, the photo spans the view: no empty band beside it.
    @Test(arguments: ["portrait-1", "portrait-6"], [200.0, 340.0, 470.0])
    func photoAlwaysSpansTheWidth(sample: String, panel: Double) throws {
        let anchors = DrapeAnchors(result: try Samples.result(sample))
        let insets = EdgeInsets(top: 120, leading: 12, bottom: CGFloat(panel), trailing: 12)
        let layout = DrapeLayout(anchors: anchors, viewSize: Self.phone, insets: insets)
        #expect(layout.imageFrame.minX <= 0.001)
        #expect(layout.imageFrame.maxX >= Self.phone.width - 0.001)
        #expect(layout.imageFrame.minY <= 0.001)
    }

    @Test func necklaceLiesOnTheDrape() throws {
        let anchors = DrapeAnchors(result: try Samples.result("portrait-1"))
        let layout = DrapeLayout(anchors: anchors, viewSize: Self.phone, insets: Self.insets)
        let (chain, pendant) = layout.necklace
        #expect(layout.outline.contains(pendant))
        #expect(chain.boundingRect.minY >= layout.chinY)
    }
}
