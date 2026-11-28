import BriscadCore
import BriscadGeometry
import Foundation

/// Light fittings, with their photometric data (luminous flux, colour temperature, beam) so a
/// renderer can light the scene with them.
///
/// Local frames: ceiling fittings (downlight, pendant, globe, ceiling) have their origin at the
/// ceiling surface on the fitting's axis and hang below it (z ≤ 0). A wall light sits on the
/// wall at y = depth (like a cabinet's back), centred on x = 0, its axis at z = 0. An LED strip
/// runs along x from 0 to `length` under a shelf or ceiling (z ≤ 0), facing down, or up when
/// `facesUp`. Floor and table lamps stand on z = 0 centred on the origin.
///
/// Material slots: 0 housing, 1 diffuser / emitting surface, 2 metal (cord, stand, canopy),
/// 3 shade.
public struct LightSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case downlight, pendant, globe, ceiling, wall, ledStrip, floorLamp, tableLamp
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .downlight: "Downlight"
            case .pendant: "Pendel"
            case .globe: "Pendel kule"
            case .ceiling: "Taklampe"
            case .wall: "Vegglampe"
            case .ledStrip: "LED-list"
            case .floorLamp: "Gulvlampe"
            case .tableLamp: "Bordlampe"
            }
        }
        /// Usual fitting: diameter (or width), drop / height, flux (lm), beam (degrees, full).
        public var defaults: (diameter: Double, drop: Double, lumens: Double, beam: Double) {
            switch self {
            case .downlight: (85, 0, 600, 60)
            case .pendant: (400, 700, 1500, 120)
            case .globe: (300, 600, 1200, 360)
            case .ceiling: (350, 0, 1800, 160)
            case .wall: (110, 0, 500, 360)
            case .ledStrip: (16, 0, 1000, 120)
            case .floorLamp: (450, 1600, 1500, 360)
            case .tableLamp: (300, 500, 500, 360)
            }
        }
        /// Portable lamps are furnishing; fixed fittings belong to the building.
        public var isPortable: Bool { self == .floorLamp || self == .tableLamp }
    }

    public var kind: Kind
    /// Diameter of the fitting or shade (the LED strip's profile width), mm.
    public var diameter: Double
    /// Pendants: ceiling to the shade's underside. Floor and table lamps: overall height.
    public var drop: Double
    /// LED strip: length along x, mm.
    public var length: Double
    /// Luminous flux, lumens.
    public var lumens: Double
    /// Correlated colour temperature, kelvin.
    public var kelvin: Double
    /// Full beam angle, degrees (360 for an omnidirectional source).
    public var beamAngle: Double
    /// LED strip mounted on top of a unit, lighting the ceiling.
    public var facesUp: Bool?
    /// Only the light source, no fitting drawn: the visible lamp is an imported model (a
    /// designer lamp from a model library) standing in the same place.
    public var fixtureHidden: Bool?

    public init(kind: Kind, diameter: Double? = nil, drop: Double? = nil, length: Double = 1000,
                lumens: Double? = nil, kelvin: Double = 2700, beamAngle: Double? = nil, facesUp: Bool? = nil, fixtureHidden: Bool? = nil) {
        let d = kind.defaults
        self.kind = kind
        self.diameter = diameter ?? d.diameter
        self.drop = drop ?? d.drop
        self.length = length
        self.lumens = lumens ?? (kind == .ledStrip ? d.lumens * length / 1000 : d.lumens)
        self.kelvin = kelvin
        self.beamAngle = beamAngle ?? d.beam
        self.facesUp = facesUp
        self.fixtureHidden = fixtureHidden
    }

    public var title: String { kind.title }

    /// A light source for a renderer, in the fitting's local frame: where it is, which way it
    /// shines (nil = all round) and its share of the flux.
    public struct Emitter: Sendable, Equatable {
        public var position: Vec3
        public var direction: Vec3?
        public var lumens: Double
    }

    public var emitters: [Emitter] {
        let down = Vec3(0, 0, -1)
        switch kind {
        case .downlight: return [Emitter(position: Vec3(0, 0, -5), direction: down, lumens: lumens)]
        case .ceiling: return [Emitter(position: Vec3(0, 0, -70), direction: down, lumens: lumens)]
        case .pendant: return [Emitter(position: Vec3(0, 0, -drop + diameter * 0.2), direction: down, lumens: lumens)]
        case .globe: return [Emitter(position: Vec3(0, 0, -drop + diameter / 2), direction: nil, lumens: lumens)]
        case .wall: return [Emitter(position: Vec3(0, depthWall / 2, 0), direction: nil, lumens: lumens)]
        case .floorLamp: return [Emitter(position: Vec3(0, 0, drop - shadeHeight / 2), direction: nil, lumens: lumens)]
        case .tableLamp: return [Emitter(position: Vec3(0, 0, drop - shadeHeight / 2), direction: nil, lumens: lumens)]
        case .ledStrip:
            let n = max(1, Int((length / 500).rounded(.up)))
            return (0..<n).map { k in
                Emitter(position: Vec3(length * (Double(k) + 0.5) / Double(n), diameter / 2, facesUp == true ? 2 : -10),
                        direction: facesUp == true ? Vec3(0, 0, 1) : down, lumens: lumens / Double(n))
            }
        }
    }

    var depthWall: Double { 110 }
    var shadeHeight: Double { kind == .floorLamp ? 320 : diameter * 0.75 }

    /// Approximate linear RGB of a black body at this colour temperature (normalised to 1).
    public var colorRGB: SIMD3<Double> {
        // Tanner Helland's fit, in sRGB, then to linear.
        let t = kelvin / 100
        let r: Double = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592)
        let g: Double = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661 : 288.1221695283 * pow(t - 60, -0.0755148492)
        let b: Double = t >= 66 ? 255 : (t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307)
        func lin(_ v: Double) -> Double { pow(min(255, max(0, v)) / 255, 2.2) }
        let c = SIMD3(lin(r), lin(g), lin(b))
        return c / max(c.x, max(c.y, c.z))
    }
}

public enum LightGenerator {
    public static func mesh(_ s: LightSpec) -> TriMesh {
        if s.fixtureHidden == true { return TriMesh() }
        var housing = TriMesh(), diffuser = TriMesh(), metal = TriMesh(), shade = TriMesh()
        let r = s.diameter / 2, o = Vec2.zero
        switch s.kind {
        case .downlight:
            // Recessed: a thin bezel proud of the ceiling and the lens just inside it.
            housing.append(TriMesh.extrude(Polygon2(outer: Shapes.circle(o, r + 8, 32), holes: [Shapes.circle(o, r - 6, 32)]).normalized(),
                                           on: Plane(origin: Vec3(0, 0, -4), normal: .unitZ), height: 4))
            diffuser.append(Shapes.cylinder(o, r - 6, -3, -1, 32))
        case .ceiling:
            // Surface mounted disc with an opal underside.
            housing.append(Shapes.cylinder(o, r, -60, 0, 48))
            diffuser.append(Shapes.lathe(o, [(0, -75), (r * 0.7, -72), (r - 6, -62), (r - 6, -58)], 48))
        case .pendant:
            // Ceiling canopy, a cord, a spun dome shade with a diffuser across its mouth.
            let bottom = -s.drop, sh = max(120, s.diameter * 0.5)
            metal.append(Shapes.cylinder(o, 50, -25, 0, 24))
            metal.append(Shapes.cylinder(o, 3, bottom + sh, -25, 8))
            // Quarter-ellipse dome from the mouth (radius r) up to the cord.
            let prof: [(Double, Double)] = (0...10).map { k in
                let a = Double.pi / 2 * Double(k) / 10
                return (max(15, r * cos(a)), bottom + sh * sin(a))
            }
            shade.append(Shapes.lathe(o, prof, 48))
            diffuser.append(Shapes.cylinder(o, r - 10, bottom + sh * 0.18, bottom + sh * 0.2, 48))
        case .globe:
            let bottom = -s.drop
            metal.append(Shapes.cylinder(o, 45, -25, 0, 24))
            metal.append(Shapes.cylinder(o, 3, bottom + s.diameter - 10, -25, 8))
            diffuser.append(Shapes.ellipsoid(Vec3(0, 0, bottom + r), r, r, 40))
        case .wall:
            // A short cylinder off a wall plate, opal both ends (up and down light).
            let y = s.depthWall / 2
            housing.append(Shapes.box(-40, s.depthWall - 10, -80, 40, s.depthWall, 80))
            housing.append(Shapes.cylinder(Vec2(0, y), r * 0.5, -90, 90, 32))
            diffuser.append(Shapes.cylinder(Vec2(0, y), r * 0.45, -95, -90, 32))
            diffuser.append(Shapes.cylinder(Vec2(0, y), r * 0.45, 90, 95, 32))
        case .ledStrip:
            // Aluminium profile with an opal cover on the lit face.
            let up = s.facesUp == true
            metal.append(Shapes.box(0, 0, up ? 0 : -9, s.length, s.diameter, up ? 7 : -2))
            diffuser.append(Shapes.box(0, 2, up ? 7 : -11, s.length, s.diameter - 2, up ? 9 : -9))
        case .floorLamp, .tableLamp:
            // Weighted base, a slim stem and a drum (floor) or tapered (table) linen shade lit
            // from inside: the shade itself is the emitting surface.
            let h = s.drop, shH = s.shadeHeight
            let baseR = s.kind == .floorLamp ? 150.0 : r * 0.45
            metal.append(Shapes.lathe(o, [(0, 0), (baseR, 0), (baseR, 18), (baseR * 0.6, 30), (0, 32)], 32))
            metal.append(Shapes.cylinder(o, s.kind == .floorLamp ? 11 : 9, 30, h - shH * 0.5, 12))
            let rb = s.kind == .floorLamp ? r : r, rt = s.kind == .floorLamp ? r : r * 0.7
            diffuser.append(Shapes.lathe(o, [(rb, h - shH), (rt, h)], 48))
            diffuser.append(TriMesh.extrude(Polygon2(outer: Shapes.circle(o, rt, 48), holes: [Shapes.circle(o, rt - 4, 48)]).normalized(),
                                            on: Plane(origin: Vec3(0, 0, h - 2), normal: .unitZ), height: 2))
        }
        var m = TriMesh()
        m.append(housing, slot: 0)
        m.append(diffuser, slot: 1)
        m.append(metal, slot: 2)
        m.append(shade, slot: 3)
        return m
    }

    public static func snapPoints(_ s: LightSpec) -> [Vec3] {
        s.kind == .ledStrip ? [.zero, Vec3(s.length, 0, 0)] : [.zero]
    }
}
