import BriscadCore
import BriscadGeometry
import Foundation

/// A free-standing round wood stove (peisovn) with its flue: a single-wall black flue pipe
/// straight up from the stove top, an insulated steel chimney from `insulatedFrom` through the
/// roof to the outlet at `flueTop`, with a rain cap; a non-combustible hearth plate on the floor.
///
/// Local frame: the stove's axis on the origin, the floor at z = 0, the door facing −y.
/// Material slots: 0 black steel (body, pipes), 1 door glass, 2 the fire behind it (glows),
/// 3 hearth plate.
public struct FireplaceSpec: Codable, Sendable, Equatable, Hashable {
    public var diameter: Double
    public var height: Double
    /// Single-wall flue pipe and insulated chimney outer diameters.
    public var flueDiameter: Double
    public var chimneyDiameter: Double
    /// Heights above the floor: where the insulated chimney starts and the outlet.
    public var insulatedFrom: Double
    public var flueTop: Double
    /// Hearth plate: in front of the door and either side of it (common Norwegian practice:
    /// at least 300 in front and 150 to each side of the opening; the stove's manual rules).
    public var hearthFront: Double
    public var hearthSide: Double
    /// Door opening width (for the hearth's side margins).
    public var doorWidth: Double
    /// Nominal output, kW (for the schedule).
    public var output: Double

    public init(diameter: Double = 480, height: Double = 1100, flueDiameter: Double = 150, chimneyDiameter: Double = 230,
                insulatedFrom: Double = 2300, flueTop: Double = 6000, hearthFront: Double = 300, hearthSide: Double = 150,
                doorWidth: Double = 250, output: Double = 6) {
        self.diameter = diameter
        self.height = height
        self.flueDiameter = flueDiameter
        self.chimneyDiameter = chimneyDiameter
        self.insulatedFrom = insulatedFrom
        self.flueTop = flueTop
        self.hearthFront = hearthFront
        self.hearthSide = hearthSide
        self.doorWidth = doorWidth
        self.output = output
    }

    public var title: String { "Peisovn" }
    var radius: Double { diameter / 2 }
    /// The flat front the door sits in (the round body is cut back to it).
    var frontY: Double { -(radius - 35) }

    /// The hearth plate's outline: round the stove with a margin, and out in front of the door.
    public var hearthOutline: [Vec2] {
        let half = max(radius + 60, doorWidth / 2 + hearthSide)
        return Shapes.roundedRect(-half, frontY - hearthFront, half, radius + 60, 40)
    }

    /// Plan symbol: hearth, stove body, flue.
    public var planRings: [[Vec2]] {
        [hearthOutline, bodyOutline, Shapes.circle(.zero, chimneyDiameter / 2, 24)]
    }

    var bodyOutline: [Vec2] {
        // The circle with its front cut flat at frontY.
        let r = radius, fy = frontY
        let a0 = asin(fy / r)                    // angle where the flat meets the circle (negative)
        let start = a0, end = Double.pi - a0
        var pts: [Vec2] = []
        let n = 40
        for k in 0...n {
            let a = start + (end - start) * Double(k) / Double(n)
            pts.append(Vec2(r * cos(a), r * sin(a)))
        }
        return pts
    }
}

public enum FireplaceGenerator {
    public static func mesh(_ s: FireplaceSpec) -> TriMesh {
        var steel = TriMesh(), glass = TriMesh(), fire = TriMesh(), hearth = TriMesh()
        let r = s.radius, h = s.height, fy = s.frontY
        // Hearth plate, 10 thick.
        hearth.append(Shapes.prism(s.hearthOutline, 0, 10))
        // Pedestal, body with a flat front, a top plate slightly proud.
        steel.append(Shapes.cylinder(.zero, r * 0.75, 10, 130, 32))
        steel.append(Shapes.prism(s.bodyOutline, 130, h - 20))
        steel.append(Shapes.cylinder(.zero, r + 8, h - 20, h, 48))
        // Door: the fire just in front of the flat front, the glass in front of that, a frame
        // and a handle.
        let dw = s.doorWidth / 2, z0 = 430.0, z1 = 880.0
        fire.append(Shapes.box(-dw + 15, fy - 3, z0 + 20, dw - 15, fy - 1, z0 + 230))
        glass.append(Shapes.box(-dw, fy - 8, z0, dw, fy - 5, z1))
        steel.append(Shapes.box(-dw - 20, fy - 6, z0 - 20, -dw, fy, z1 + 20))
        steel.append(Shapes.box(dw, fy - 6, z0 - 20, dw + 20, fy, z1 + 20))
        steel.append(Shapes.box(-dw - 20, fy - 6, z0 - 20, dw + 20, fy, z0))
        steel.append(Shapes.box(-dw - 20, fy - 6, z1, dw + 20, fy, z1 + 20))
        steel.append(Shapes.box(dw - 10, fy - 40, z0 + 180, dw + 5, fy - 6, z0 + 300))
        // Ash drawer front under the door.
        steel.append(Shapes.box(-dw, fy - 4, 200, dw, fy, 330))
        // Flue: single wall from the stove top, insulated chimney from insulatedFrom, a collar
        // where they meet, and a rain cap over the outlet.
        let fr = s.flueDiameter / 2, cr = s.chimneyDiameter / 2
        steel.append(Shapes.cylinder(.zero, fr, h, s.insulatedFrom, 24))
        steel.append(Shapes.cylinder(.zero, cr + 15, s.insulatedFrom, s.insulatedFrom + 60, 32))
        steel.append(Shapes.cylinder(.zero, cr, s.insulatedFrom + 60, s.flueTop, 32))
        steel.append(Shapes.cylinder(.zero, cr + 10, s.flueTop - 30, s.flueTop, 32))
        steel.append(Shapes.lathe(.zero, [(cr + 80, s.flueTop + 110), (cr + 70, s.flueTop + 125), (20, s.flueTop + 200), (0, s.flueTop + 202)], 32))
        for k in 0..<4 {
            let a = Double.pi / 2 * Double(k) + Double.pi / 4
            let p = Vec2(cos(a), sin(a)) * (cr - 10)
            steel.append(Shapes.cylinder(p, 6, s.flueTop, s.flueTop + 115, 8))
        }
        var m = TriMesh()
        m.append(steel, slot: 0)
        m.append(glass, slot: 1)
        m.append(fire, slot: 2)
        m.append(hearth, slot: 3)
        return m
    }

    public static func snapPoints(_ s: FireplaceSpec) -> [Vec3] {
        [.zero, Vec3(0, 0, s.height), Vec3(0, 0, s.flueTop)]
    }
}
