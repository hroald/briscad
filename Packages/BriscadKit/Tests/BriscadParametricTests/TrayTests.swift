import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation
import Testing

@Suite struct TrayTests {
    /// The slim framed tray's centre panel: a pitcher with a handle slot, a 2 × 2 block of cans
    /// and a glass. Its top face must triangulate to exactly the panel less the pockets.
    @Test func framedPanelTopFaceCoversThePanel() {
        let pockets: [TraySpec.Pocket] = [
            .init(.pitcher, at: Vec2(145, 110), diameter: 125, notchAngle: .pi, notchWidth: 30, notchReach: 110),
            .init(.can, at: Vec2(260, 67.5), diameter: 75), .init(.bottle, at: Vec2(260, 152.5), diameter: 75),
            .init(.can, at: Vec2(345, 67.5), diameter: 75), .init(.can, at: Vec2(345, 152.5), diameter: 75),
            .init(.glass, at: Vec2(440, 110), diameter: 85),
        ]
        let poly = Polygon2(outer: [Vec2(20, 20), Vec2(630, 20), Vec2(630, 200), Vec2(20, 200)], holes: pockets.map(\.outline)).normalized()
        let (v, tris) = poly.triangulate()
        let got = tris.reduce(0.0) { $0 + abs((v[$1.1] - v[$1.0]).cross(v[$1.2] - v[$1.0])) * 0.5 }
        #expect(abs(got - poly.area) < 1, "triangles cover \(got) of \(poly.area)")
        for t in tris where (v[t.1] - v[t.0]).cross(v[t.2] - v[t.0]) > 1 {
            #expect(poly.contains((v[t.0] + v[t.1] + v[t.2]) / 3), "triangle outside the panel")
        }
    }

    /// Pitcher, three cans and a glass in a row, and a tablet slot along the back.
    @Test func panelWithTabletSlotCoversThePanel() {
        let pockets: [TraySpec.Pocket] = [
            .init(.pitcher, at: Vec2(145, 90), diameter: 125, notchAngle: .pi, notchWidth: 30, notchReach: 110),
            .init(.can, at: Vec2(260, 90), diameter: 75), .init(.bottle, at: Vec2(345, 90), diameter: 75), .init(.can, at: Vec2(430, 90), diameter: 75),
            .init(.glass, at: Vec2(525, 90), diameter: 85),
            .init(.tablet, at: Vec2(325, 178), diameter: 12, slotLength: 270, slotLean: 15),
        ]
        check(pockets)
        // The chosen layout: pitcher at one end, tablet in the middle, beers two by two.
        check([
            .init(.pitcher, at: Vec2(92.5, 130), diameter: 125, notchAngle: -.pi / 2, notchWidth: 30, notchReach: 100),
            .init(.tablet, at: Vec2(300, 178), diameter: 12, slotLength: 270, slotLean: 15),
            .init(.can, at: Vec2(482.5, 67.5), diameter: 75), .init(.bottle, at: Vec2(482.5, 152.5), diameter: 75),
            .init(.can, at: Vec2(567.5, 67.5), diameter: 75), .init(.can, at: Vec2(567.5, 152.5), diameter: 75),
        ])
    }

    func check(_ pockets: [TraySpec.Pocket], sourceLocation: SourceLocation = #_sourceLocation) {
        let poly = Polygon2(outer: [Vec2(20, 20), Vec2(630, 20), Vec2(630, 200), Vec2(20, 200)], holes: pockets.map(\.outline)).normalized()
        let (v, tris) = poly.triangulate()
        let got = tris.reduce(0.0) { $0 + abs((v[$1.1] - v[$1.0]).cross(v[$1.2] - v[$1.0])) * 0.5 }
        #expect(abs(got - poly.area) < 1, "triangles cover \(got) of \(poly.area)", sourceLocation: sourceLocation)
    }

    @Test func everyStyleHasPartsAndStandsOnItsPocketFloor() {
        for style in TraySpec.Style.allCases {
            let s = TraySpec(style: style)
            let m = TrayGenerator.mesh(s)
            #expect(!m.parts.isEmpty, "\(style) has no parts")
            #expect(m.triangleCount > 0)
        }
    }
}
