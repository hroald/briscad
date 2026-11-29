import BriscadCore
import BriscadGeometry
import Foundation

// MARK: - Equipment

/// Technical equipment: the ventilation unit, water heater, pressure tank, pipe-in-pipe
/// manifold, electrical panel, water inlet and roof hoods. Local frame like a cabinet: x
/// along the wall (0 … width), the front at y = 0, the back at y = depth, z from the floor;
/// the body starts at `baseZ` (on legs or a bracket below that).
public struct EquipmentSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case ventilationUnit, waterHeater, pressureTank, manifold, electricalPanel, waterInlet, roofHood
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .ventilationUnit: "Ventilasjonsaggregat"
            case .waterHeater: "Varmtvannsbereder"
            case .pressureTank: "Trykktank"
            case .manifold: "Fordelerskap rør-i-rør"
            case .electricalPanel: "Sikringsskap"
            case .waterInlet: "Vanninntak"
            case .roofHood: "Takhatt"
            }
        }
        /// Round bodies (tanks, hoods, inlet pipe) use `width` as the diameter.
        public var isRound: Bool { self == .waterHeater || self == .pressureTank || self == .roofHood || self == .waterInlet }
    }

    public var kind: Kind
    public var width: Double
    public var depth: Double
    public var height: Double
    public var baseZ: Double
    /// Ventilation unit: nominal airflow (m³/h), temperature efficiency of the heat
    /// recovery (0–1) and specific fan power (kW/(m³/s)).
    public var airflow: Double?
    public var heatRecovery: Double?
    public var sfp: Double?
    /// Tanks: volume (litres).
    public var volume: Double?

    public init(kind: Kind, width: Double, depth: Double, height: Double, baseZ: Double = 0,
                airflow: Double? = nil, heatRecovery: Double? = nil, sfp: Double? = nil, volume: Double? = nil) {
        self.kind = kind
        self.width = width
        self.depth = depth
        self.height = height
        self.baseZ = baseZ
        self.airflow = airflow
        self.heatRecovery = heatRecovery
        self.sfp = sfp
        self.volume = volume
    }

    /// Ventilation unit: duct connections on top, west to east: outdoor air, exhaust air,
    /// supply, extract (local coordinates).
    public var ports: [Vec3] {
        guard kind == .ventilationUnit else { return [] }
        return [0.125, 0.375, 0.625, 0.875].map { Vec3(width * $0, depth / 2, baseZ + height) }
    }

    public var label: String {
        switch kind {
        case .ventilationUnit: "Aggregat"
        case .waterHeater: volume.map { "VVB \(Int($0)) L" } ?? "VVB"
        case .pressureTank: "Trykktank"
        case .manifold: "Fordelerskap"
        case .electricalPanel: "Sikringsskap"
        case .waterInlet: "Vanninntak"
        case .roofHood: "Takhatt"
        }
    }
}

public enum EquipmentGenerator {
    /// Slot 0 body, slot 1 steel (connections, legs, pipes), slot 2 front details.
    public static func mesh(_ s: EquipmentSpec) -> TriMesh {
        var body = TriMesh(), steel = TriMesh(), detail = TriMesh()
        let z0 = s.baseZ, z1 = s.baseZ + s.height
        switch s.kind {
        case .ventilationUnit:
            body.append(TriMesh.box(origin: Vec3(0, 0, z0), size: Vec3(s.width, s.depth, s.height)))
            detail.append(TriMesh.box(origin: Vec3(40, -4, z0 + 40), size: Vec3(s.width - 80, 4, s.height - 80)))   // front panel
            for p in s.ports { steel.append(Mech.cylinder(centre: Vec2(p.x, p.y), radius: 82, z0: z1, z1: z1 + 60)) }
            if z0 > 50 {   // stand
                for (x, y) in [(20.0, 20.0), (s.width - 60, 20), (20, s.depth - 60), (s.width - 60, s.depth - 60)] {
                    steel.append(TriMesh.box(origin: Vec3(x, y, 0), size: Vec3(40, 40, z0)))
                }
            }
        case .waterHeater, .pressureTank:
            let c = Vec2(s.width / 2, s.width / 2)
            body.append(Mech.cylinder(centre: c, radius: s.width / 2, z0: z0, z1: z1))
            steel.append(Mech.cylinder(centre: c + Vec2(-s.width * 0.2, 0), radius: 14, z0: z1, z1: z1 + 120))
            steel.append(Mech.cylinder(centre: c + Vec2(s.width * 0.2, 0), radius: 14, z0: z1, z1: z1 + 120))
        case .manifold, .electricalPanel:
            body.append(TriMesh.box(origin: Vec3(0, 0, z0), size: Vec3(s.width, s.depth, s.height)))
            detail.append(TriMesh.box(origin: Vec3(20, -3, z0 + 20), size: Vec3(s.width - 40, 3, s.height - 40)))   // door
            steel.append(TriMesh.box(origin: Vec3(s.width - 60, -12, z0 + s.height / 2 - 40), size: Vec3(16, 12, 80)))
        case .waterInlet:
            let c = Vec2(s.width / 2, s.width / 2)
            steel.append(Mech.cylinder(centre: c, radius: s.width / 2, z0: z0, z1: z1))
            body.append(TriMesh.box(origin: Vec3(c.x - 45, c.y - 45, z1 - 220), size: Vec3(90, 90, 110)))   // main valve and meter
        case .roofHood:
            let c = Vec2(s.width / 2, s.width / 2)
            body.append(Mech.cylinder(centre: c, radius: s.width / 2, z0: z0, z1: z1 - 60))
            body.append(Mech.cylinder(centre: c, radius: s.width / 2 + 80, z0: z1 - 60, z1: z1))
        }
        var m = TriMesh()
        m.append(body, slot: 0)
        m.append(steel, slot: 1)
        m.append(detail, slot: 2)
        return m
    }

    public static func snapPoints(_ s: EquipmentSpec) -> [Vec3] {
        s.ports + [Vec3(0, 0, s.baseZ), Vec3(s.width, 0, s.baseZ)]
    }
}

// MARK: - Ducts

/// A round ventilation duct along a polyline (world-like local coordinates, usually the
/// identity transform). Bends sit at the interior points.
public struct DuctSpec: Codable, Sendable, Equatable, Hashable {
    public enum System: String, Codable, Sendable, CaseIterable, Identifiable {
        case supply, extract, outdoor, exhaust, kitchenHood
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .supply: "Tilluft"
            case .extract: "Avtrekk"
            case .outdoor: "Uteluft"
            case .exhaust: "Avkast"
            case .kitchenHood: "Kjøkkenavtrekk"
            }
        }
        /// Outdoor and exhaust air run cold: insulated (and drawn black).
        public var isInsulated: Bool { self == .outdoor || self == .exhaust || self == .kitchenHood }
        /// System colour (sRGB 0…1) for colour-coded views and drawings, after the usual
        /// EN 16798-3 scheme: outdoor air green, supply blue, extract yellow, exhaust brown;
        /// the kitchen hood's own run purple.
        public var colorRGB: (r: Double, g: Double, b: Double) {
            switch self {
            case .outdoor: (0.20, 0.66, 0.29)
            case .supply: (0.16, 0.45, 0.85)
            case .extract: (0.95, 0.74, 0.10)
            case .exhaust: (0.55, 0.33, 0.16)
            case .kitchenHood: (0.58, 0.32, 0.72)
            }
        }
    }

    public var path: [Vec3]
    public var diameter: Double
    public var system: System
    /// Air through this run (m³/h), for the velocity check.
    public var airflow: Double?

    public init(path: [Vec3], diameter: Double, system: System, airflow: Double? = nil) {
        self.path = path
        self.diameter = diameter
        self.system = system
        self.airflow = airflow
    }

    public var length: Double {
        guard path.count > 1 else { return 0 }
        return (1..<path.count).reduce(0) { $0 + path[$1].distance(to: path[$1 - 1]) }
    }
    public var bends: Int { max(0, path.count - 2) }
    /// Air velocity (m/s) at `airflow`.
    public var velocity: Double? {
        airflow.map { $0 / 3600 / (Double.pi * pow(diameter / 2000, 2)) }
    }

    /// Standard sizes: the smallest that keeps the air speed at or below `maxVelocity`.
    public static func size(for airflow: Double, maxVelocity: Double = 3) -> Double {
        for d in [100.0, 125, 160, 200, 250, 315] where airflow / 3600 / (Double.pi * pow(d / 2000, 2)) <= maxVelocity { return d }
        return 400
    }
}

public enum DuctGenerator {
    public static func mesh(_ s: DuctSpec) -> TriMesh {
        var m = TriMesh()
        let r = s.diameter / 2
        guard s.path.count >= 2 else { return m }
        for i in 1..<s.path.count {
            var a = s.path[i - 1], b = s.path[i]
            let d = (b - a).normalized
            guard (b - a).length > 1 else { continue }
            // Run into the bends by the radius so the corners close.
            if i > 1 { a = a - d * r }
            if i < s.path.count - 1 { b = b + d * r }
            m.append(Mech.tube(from: a, to: b, radius: r))
        }
        m.setSlot(0)
        return m
    }

    public static func snapPoints(_ s: DuctSpec) -> [Vec3] { s.path }
}

// MARK: - Air terminals

/// A supply or extract valve. Local frame: the face's centre at the origin; a ceiling valve
/// faces down (−z), a wall valve faces −y, a floor grille faces up (+z), flush with the
/// floor surface (along local x).
public struct AirTerminalSpec: Codable, Sendable, Equatable, Hashable {
    public enum Role: String, Codable, Sendable, CaseIterable { case supply, extract }
    public enum Mount: String, Codable, Sendable, CaseIterable { case ceiling, wall, floor }

    public var role: Role
    public var airflow: Double
    public var diameter: Double
    public var mount: Mount
    /// An exterior wall grille (outdoor air or exhaust): square, louvred, with a rain hood.
    public var exterior: Bool?
    /// A linear slot grille (600 × 80) set flush in a boxing, instead of a round valve.
    public var linear: Bool?

    public init(role: Role, airflow: Double, diameter: Double = 125, mount: Mount = .ceiling, exterior: Bool? = nil) {
        self.exterior = exterior
        self.role = role
        self.airflow = airflow
        self.diameter = diameter
        self.mount = mount
    }

    public var title: String {
        if exterior == true { return role == .supply ? "Veggrist uteluft" : "Veggrist avkast" }
        return role == .supply ? "Tilluftsventil" : "Avtrekksventil"
    }
}

public enum AirTerminalGenerator {
    public static func mesh(_ s: AirTerminalSpec) -> TriMesh {
        if s.mount == .floor {
            // Linear floor grille (1000 × 100, steel bars across), flush in the floor; set in
            // front of glazing it washes the glass with the supply air.
            var frame = TriMesh(), slot = TriMesh()
            let L = 1000.0, B = 100.0
            frame.append(TriMesh.box(origin: Vec3(-L / 2, -B / 2, -2), size: Vec3(L, 10, 3)))
            frame.append(TriMesh.box(origin: Vec3(-L / 2, B / 2 - 10, -2), size: Vec3(L, 10, 3)))
            frame.append(TriMesh.box(origin: Vec3(-L / 2, -B / 2, -2), size: Vec3(10, B, 3)))
            frame.append(TriMesh.box(origin: Vec3(L / 2 - 10, -B / 2, -2), size: Vec3(10, B, 3)))
            var x = -L / 2 + 20
            while x < L / 2 - 20 { frame.append(TriMesh.box(origin: Vec3(x, -B / 2 + 10, -2), size: Vec3(4, B - 20, 3))); x += 16 }
            slot.append(TriMesh.box(origin: Vec3(-L / 2 + 10, -B / 2 + 10, -3), size: Vec3(L - 20, B - 20, 1)))
            var g = TriMesh()
            g.append(frame, slot: 0)
            g.append(slot, slot: 1)
            return g
        }
        if s.linear == true {
            // Flush slot grille facing −y: a thin frame (slot 0) round a dark slot (slot 1).
            var frame = TriMesh(), slot = TriMesh()
            frame.append(TriMesh.box(origin: Vec3(-300, -4, -40), size: Vec3(600, 4, 12)))
            frame.append(TriMesh.box(origin: Vec3(-300, -4, 28), size: Vec3(600, 4, 12)))
            frame.append(TriMesh.box(origin: Vec3(-300, -4, -28), size: Vec3(12, 4, 56)))
            frame.append(TriMesh.box(origin: Vec3(288, -4, -28), size: Vec3(12, 4, 56)))
            slot.append(TriMesh.box(origin: Vec3(-288, -2, -28), size: Vec3(576, 2, 56)))
            var g = TriMesh()
            g.append(frame, slot: 0)
            g.append(slot, slot: 1)
            return g
        }
        if s.exterior == true {
            // Square louvred grille on the facade, facing −y: frame, slats sloping down and
            // out, and a hood over the top.
            var g = TriMesh()
            let a = s.diameter / 2 + 90
            g.append(TriMesh.box(origin: Vec3(-a, -15, -a), size: Vec3(2 * a, 15, 14)))
            g.append(TriMesh.box(origin: Vec3(-a, -15, a - 14), size: Vec3(2 * a, 15, 14)))
            g.append(TriMesh.box(origin: Vec3(-a, -15, -a), size: Vec3(14, 15, 2 * a)))
            g.append(TriMesh.box(origin: Vec3(a - 14, -15, -a), size: Vec3(14, 15, 2 * a)))
            var z = -a + 30
            while z < a - 30 {
                g.append(TriMesh.box(origin: Vec3(-a + 14, -22, z), size: Vec3(2 * a - 28, 20, 6)))
                z += 28
            }
            g.append(TriMesh.box(origin: Vec3(-a - 10, -70, a), size: Vec3(2 * a + 20, 70, 8)))   // hood
            g.setSlot(0)
            return g
        }
        var m = TriMesh(), rim = TriMesh()
        let R = s.diameter / 2 + 50
        // A plate with a raised centre cone (supply) or a flat disc (extract).
        m.append(Mech.cylinder(centre: .zero, radius: R, z0: -12, z1: 0))
        rim.append(Mech.cylinder(centre: .zero, radius: s.role == .supply ? R * 0.55 : R * 0.7, z0: s.role == .supply ? -45 : -22, z1: -12))
        m.append(rim)
        if s.mount == .wall {
            // Turn the face from −z to −y.
            m = m.transformed(by: .rotation(angle: -.pi / 2, axis: .unitX))
        }
        m.setSlot(0)
        return m
    }
}

// MARK: - Geometry helpers

enum Mech {
    /// A vertical cylinder (16-gon).
    static func cylinder(centre c: Vec2, radius r: Double, z0: Double, z1: Double, sides: Int = 16) -> TriMesh {
        let ring = (0..<sides).map { k -> Vec2 in
            let a = 2 * Double.pi * Double(k) / Double(sides)
            return Vec2(c.x + r * cos(a), c.y + r * sin(a))
        }
        return TriMesh.extrude(Polygon2(outer: ring).normalized(), on: Plane(origin: Vec3(0, 0, z0), normal: .unitZ), height: z1 - z0)
    }

    /// A closed tube (12-gon) along a segment.
    static func tube(from a: Vec3, to b: Vec3, radius r: Double, sides: Int = 12) -> TriMesh {
        let d = (b - a).normalized
        let helper = abs(d.z) < 0.9 ? Vec3.unitZ : Vec3.unitX
        let u = d.cross(helper).normalized, v = d.cross(u).normalized
        let ring = (0..<sides).map { k -> Vec3 in
            let t = 2 * Double.pi * Double(k) / Double(sides)
            return u * (r * cos(t)) + v * (r * sin(t))
        }
        var m = TriMesh()
        for k in 0..<sides {
            let p0 = a + ring[k], p1 = a + ring[(k + 1) % sides], q0 = b + ring[k], q1 = b + ring[(k + 1) % sides]
            let mid = (ring[k] + ring[(k + 1) % sides]).normalized
            let base = UInt32(m.positions.count)
            // Outward-facing quad: p0, q0, q1, p1 (wound so the normal points along `mid`).
            var quad = [p0, q0, q1, p1]
            let n = (quad[1] - quad[0]).cross(quad[2] - quad[0])
            if n.dot(mid) < 0 { quad.reverse() }
            m.positions += quad
            m.normals += Array(repeating: mid, count: 4)
            m.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        for (centre, normal) in [(a, -d), (b, d)] {
            let base = UInt32(m.positions.count)
            m.positions.append(centre); m.normals.append(normal)
            for k in 0..<sides { m.positions.append(centre + ring[k]); m.normals.append(normal) }
            for k in 0..<sides {
                let i1 = base + 1 + UInt32(k), i2 = base + 1 + UInt32((k + 1) % sides)
                let n = (m.positions[Int(i1)] - centre).cross(m.positions[Int(i2)] - centre)
                if n.dot(normal) >= 0 { m.indices += [base, i1, i2] } else { m.indices += [base, i2, i1] }
            }
        }
        return m
    }
}
