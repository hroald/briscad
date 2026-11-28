import BriscadCore
import BriscadGeometry
import Foundation

/// An electrical cable run: a polyline in world coordinates (like a duct), drawn as the
/// conduit it is pulled through. Colour-coded by its role in the circuit.
public struct CableSpec: Codable, Sendable, Equatable, Hashable {
    public enum Role: String, Codable, Sendable, CaseIterable, Identifiable {
        /// From the panel to the first fitting of a circuit (and on between rooms).
        case feed
        /// Between fittings in a room.
        case lighting
        /// From a fitting down to its switch.
        case switchLeg
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .feed: "Tilførsel"
            case .lighting: "Lyskurs"
            case .switchLeg: "Bryterledning"
            }
        }
        /// Colour (sRGB 0…1) for colour-coded views: feeds red, lighting orange, switch legs
        /// magenta — apart from the ventilation's green, blue, yellow, brown and purple.
        public var colorRGB: (r: Double, g: Double, b: Double) {
            switch self {
            case .feed: (0.80, 0.12, 0.12)
            case .lighting: (0.98, 0.50, 0.08)
            case .switchLeg: (0.85, 0.25, 0.65)
            }
        }
    }

    public var path: [Vec3]
    public var role: Role
    /// The circuit it belongs to (as named on the panel's schedule).
    public var circuit: String
    /// Cable type and conduit (Norwegian practice: PFXP 3G1,5 in a 16 mm conduit for 10 A
    /// lighting circuits).
    public var cable: String
    public var conduitDiameter: Double

    public init(path: [Vec3], role: Role, circuit: String, cable: String = "PFXP 3G1,5", conduitDiameter: Double = 16) {
        self.path = path
        self.role = role
        self.circuit = circuit
        self.cable = cable
        self.conduitDiameter = conduitDiameter
    }

    public var length: Double {
        guard path.count > 1 else { return 0 }
        return (1..<path.count).reduce(0) { $0 + path[$1].distance(to: path[$1 - 1]) }
    }
}

public enum CableGenerator {
    public static func mesh(_ s: CableSpec) -> TriMesh {
        var m = TriMesh()
        let r = s.conduitDiameter / 2
        guard s.path.count >= 2 else { return m }
        for i in 1..<s.path.count {
            var a = s.path[i - 1], b = s.path[i]
            guard (b - a).length > 1 else { continue }
            let d = (b - a).normalized
            if i > 1 { a = a - d * r }
            if i < s.path.count - 1 { b = b + d * r }
            m.append(Mech.tube(from: a, to: b, radius: r, sides: 8))
        }
        m.setSlot(0)
        return m
    }
}

/// Wall switches and ceiling junction boxes. A switch's local frame: the wall at y = depth
/// (like a cabinet's back), the plate centred on x = 0, z = 0.
public struct ElectricalDeviceSpec: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case lightSwitch, dimmer
        public var id: String { rawValue }
        public var title: String { self == .dimmer ? "Dimmer" : "Lysbryter" }
    }
    public var kind: Kind
    /// Switches side by side in one frame (one per circuit or group it controls).
    public var gangs: Int
    /// What each gang switches (for the schedule).
    public var controls: [String]

    public init(kind: Kind = .lightSwitch, gangs: Int = 1, controls: [String] = []) {
        self.kind = kind
        self.gangs = max(1, gangs)
        self.controls = controls
    }

    public var title: String { gangs > 1 ? "\(kind.title) \(gangs)-pol" : kind.title }
    public var width: Double { 80 + Double(gangs - 1) * 71 }
    public static let depth = 10.0
}

public enum ElectricalDeviceGenerator {
    public static func mesh(_ s: ElectricalDeviceSpec) -> TriMesh {
        var plate = TriMesh(), rockers = TriMesh()
        let w = s.width, d = ElectricalDeviceSpec.depth
        plate.append(Shapes.soft(-w / 2, 0, -40, w / 2, d, 40, r: 6, ease: 2))
        for k in 0..<s.gangs {
            let cx = -w / 2 + 40 + Double(k) * 71
            if s.kind == .dimmer {
                rockers.append(Shapes.soft(cx - 18, -14, -18, cx + 18, 0.5, 18, r: 17, ease: 3))   // round knob
            } else {
                rockers.append(Shapes.soft(cx - 27, -3, -27, cx + 27, 0.5, 27, r: 4, ease: 1))
            }
        }
        var m = TriMesh()
        m.append(plate, slot: 0)
        m.append(rockers, slot: 1)
        return m
    }
}
