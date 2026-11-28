import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

/// Lays out lighting circuits as cable runs: from the panel up a riser to the zone the cables
/// run in (a ceiling void, joists, or the cavity under a sloping roof), then room by room
/// along orthogonal runs to each group's fittings, daisy-chained nearest first, with a switch
/// leg from the group's first fitting down to its switch by the door.
public enum ElectricalPlanner {
    /// A group of fittings switched together, and where its switch is.
    public struct Group {
        public var name: String
        public var lights: [EntityID]
        /// Switch position on the wall face (z = its centre height) and the direction it faces
        /// (into the room). Groups sharing a position share a multi-gang frame.
        public var switchAt: Vec3
        public var switchFacing: Vec2
        /// Height of the cable zone above a point in plan (e.g. a ceiling void, or under a
        /// roof slope).
        public var zone: (Vec2) -> Double
        /// Routes for this group leave from here (for instance a point on the ridge), at the
        /// zone height; nil carries on from the previous group.
        public var via: [Vec2]
        public var dimmer: Bool
        /// The door the switch goes beside (a wall entity and the index of its door opening):
        /// when set, the switch is placed on the handle (latch) side of it, on the wall face of
        /// the room the group's fittings are in, overriding `switchAt`.
        public var door: (wall: EntityID, opening: Int)?

        public init(name: String, lights: [EntityID], switchAt: Vec3, switchFacing: Vec2, zone: @escaping (Vec2) -> Double,
                    via: [Vec2] = [], dimmer: Bool = false, door: (wall: EntityID, opening: Int)? = nil) {
            self.name = name
            self.lights = lights
            self.switchAt = switchAt
            self.switchFacing = switchFacing
            self.zone = zone
            self.via = via
            self.dimmer = dimmer
            self.door = door
        }
    }

    public struct Circuit {
        public var name: String
        /// From the panel to where the circuit enters its zone (riser, shaft): world points.
        public var riser: [Vec3]
        public var groups: [Group]
        public init(name: String, riser: [Vec3], groups: [Group]) {
            self.name = name
            self.riser = riser
            self.groups = groups
        }
    }

    /// Where a light switch goes beside a door: on the latch side (away from the hinges),
    /// `offset` beyond the opening's edge, at `height` above the wall's base, on the face
    /// towards `room` (a plan point in the room the switch serves). Returns the point on the wall
    /// face and the direction the switch faces.
    public static func switchBesideDoor(_ model: Model, wall: EntityID, opening: Int, room: Vec2,
                                        offset: Double = 150, height: Double = 1050) -> (at: Vec3, facing: Vec2)? {
        guard let e = model[wall], let w = e.content.wall, w.openings.indices.contains(opening) else { return nil }
        let o = w.openings[opening]
        guard w.points.indices.contains(o.segment) else { return nil }
        let a = w.points[o.segment], b = w.points[(o.segment + 1) % w.points.count]
        let len = a.distance(to: b)
        guard len > 1 else { return nil }
        let dir = (b - a) / len, n = dir.perpendicular
        // Latch jamb: the end away from the hinge.
        let latchS = o.hinge == .left ? o.offset + o.width + offset : o.offset - offset
        let world = model.worldTransform(of: wall)
        let centre = world.apply(toPoint: Vec3(a.x + dir.x * (o.offset + o.width / 2), a.y + dir.y * (o.offset + o.width / 2), 0)).xy
        // The face towards the room.
        let nw3 = world.apply(toNormal: Vec3(n.x, n.y, 0))
        let nw = Vec2(nw3.x, nw3.y).normalized
        let side: Double = (room - centre).dot(nw) >= 0 ? 1 : -1
        // A wall meeting this face near the latch jamb (a room corner) limits the offset: the
        // plate (80 wide) keeps 10 off it.
        let latchDir: Vec2 = o.hinge == .left ? dir : -dir
        let jamb = a + dir * (o.hinge == .left ? o.offset + o.width : o.offset) + n * (side * w.thickness / 2)
        var space = Double.infinity
        for other in model.allEntities where other.id != wall {
            guard let ow = other.content.wall, abs(ow.baseZ - w.baseZ) < 500 else { continue }
            let t = model.worldTransform(of: other.id), inv = world.inverse
            let pts = ow.points.map { inv.apply(toPoint: t.apply(toPoint: Vec3($0.x, $0.y, 0))).xy }
            let segs = ow.closed ? pts.count : pts.count - 1
            for i in 0..<max(0, segs) {
                let q0 = pts[i], q1 = pts[(i + 1) % pts.count]
                // Where the cross wall's centreline crosses the face line beyond the jamb.
                let e = q1 - q0, den = latchDir.x * e.y - latchDir.y * e.x
                guard abs(den) > 1e-9 else { continue }
                let d0 = q0 - jamb
                let s1 = (d0.x * e.y - d0.y * e.x) / den, u = (d0.x * latchDir.y - d0.y * latchDir.x) / den
                guard u >= -0.01, u <= 1.01, s1 > 0, s1 < 400 else { continue }
                let sinA = abs(den) / e.length
                space = min(space, s1 - ow.thickness / 2 / max(sinA, 0.2))
            }
        }
        let off = min(offset, max(45, space - 50))
        let latchAt = o.hinge == .left ? o.offset + o.width + off : o.offset - off
        _ = latchS
        let p = a + dir * latchAt + n * (side * w.thickness / 2)
        let pw = world.apply(toPoint: Vec3(p.x, p.y, w.baseZ + height))
        return (pw, nw * side)
    }

    /// Inserts the cable runs and switches of `circuits`. Returns the cable entities' total
    /// length per circuit (mm).
    @discardableResult
    public static func build(_ circuits: [Circuit], into b: inout TransactionBuilder) -> [String: Double] {
        var lengths: [String: Double] = [:]
        var switches: [String: (at: Vec3, facing: Vec2, controls: [String], dimmer: Bool)] = [:]
        var switchOrder: [String] = []
        for circuit in circuits {
            guard var current = circuit.riser.last else { continue }
            var feed = circuit.riser
            for group in circuit.groups {
                let points = group.lights.compactMap { id -> (EntityID, Vec3)? in
                    guard b.model[id] != nil else { return nil }
                    return (id, b.model.worldTransform(of: id).apply(toPoint: .zero))
                }
                guard !points.isEmpty else { continue }
                var group = group
                if let d = group.door {
                    let room = points.map { $0.1.xy }.reduce(Vec2.zero, +) / Double(points.count)
                    if let sw = switchBesideDoor(b.model, wall: d.wall, opening: d.opening, room: room) {
                        group.switchAt = sw.at
                        group.switchFacing = sw.facing
                    }
                }
                // Into the group: through its via points, then to the nearest fitting.
                var at2 = current.xy
                for v in group.via {
                    feed += route(from: at2, to: v, zone: group.zone, startZ: feed.last?.z ?? current.z)
                    at2 = v
                }
                var remaining = points
                remaining.sort { $0.1.xy.distance(to: at2) < $1.1.xy.distance(to: at2) }
                let first = remaining.removeFirst()
                feed += route(from: at2, to: first.1.xy, zone: group.zone, startZ: feed.last?.z ?? current.z)
                feed.append(first.1)
                insert(feed, .feed, circuit.name, into: &b, lengths: &lengths)
                // Chain the rest, nearest next.
                var last = first.1
                while !remaining.isEmpty {
                    remaining.sort { $0.1.xy.distance(to: last.xy) < $1.1.xy.distance(to: last.xy) }
                    let next = remaining.removeFirst()
                    var run = [last]
                    run += route(from: last.xy, to: next.1.xy, zone: group.zone, startZ: group.zone(last.xy))
                    run.append(next.1)
                    insert(run, .lighting, circuit.name, into: &b, lengths: &lengths)
                    last = next.1
                }
                // Switch leg: from the first fitting through the zone to above the switch and
                // straight down the wall to it.
                let sw = group.switchAt
                // The leg drops inside the wall, 30 behind the face the switch is on.
                let inWall = sw.xy - group.switchFacing.normalized * 30
                var leg = [first.1]
                leg += route(from: first.1.xy, to: inWall, zone: group.zone, startZ: group.zone(first.1.xy))
                leg.append(Vec3(inWall.x, inWall.y, sw.z + 45))
                insert(leg, .switchLeg, circuit.name, into: &b, lengths: &lengths)
                let key = "\(Int(sw.x.rounded()))|\(Int(sw.y.rounded()))|\(Int(sw.z.rounded()))"
                if switches[key] == nil { switches[key] = (sw, group.switchFacing, [], false); switchOrder.append(key) }
                switches[key]!.controls.append(group.name)
                if group.dimmer { switches[key]!.dimmer = true }
                // The next group carries on from this group's first fitting, in the zone.
                current = Vec3(first.1.x, first.1.y, group.zone(first.1.xy))
                feed = [first.1, current]
            }
        }
        for key in switchOrder {
            guard let s = switches[key] else { continue }
            let spec = ElectricalDeviceSpec(kind: s.dimmer ? .dimmer : .lightSwitch, gangs: s.controls.count, controls: s.controls)
            let angle = atan2(s.facing.x, -s.facing.y)
            // Local back (y = depth) on the wall face.
            let back = Vec2(0, ElectricalDeviceSpec.depth)
            let rb = Vec2(back.x * cos(angle) - back.y * sin(angle), back.x * sin(angle) + back.y * cos(angle))
            let o = s.at.xy - rb
            b.insert(Entity(name: "Bryter " + s.controls.joined(separator: " / "),
                            transform: .translation(Vec3(o.x, o.y, s.at.z)) * .rotation(angle: angle, axis: .unitZ),
                            content: .parametric(.electrical(spec))))
        }
        return lengths
    }

    /// An orthogonal run in the zone from `a` to `b` (x first, then y), its height following
    /// the zone every 250 mm; the first point drops or rises from `startZ` into the zone. The
    /// end point (in the zone above `b`) is included; `a` at startZ is not.
    static func route(from a: Vec2, to b: Vec2, zone: (Vec2) -> Double, startZ: Double) -> [Vec3] {
        var pts: [Vec3] = []
        if abs(startZ - zone(a)) > 1 { pts.append(Vec3(a.x, a.y, zone(a))) }
        func leg(_ p: Vec2, _ q: Vec2) {
            let len = p.distance(to: q)
            guard len > 1 else { return }
            let n = max(1, Int((len / 250).rounded(.up)))
            for k in 1...n {
                let c = p + (q - p) * (Double(k) / Double(n))
                pts.append(Vec3(c.x, c.y, zone(c)))
            }
        }
        let corner = Vec2(b.x, a.y)
        leg(a, corner)
        leg(corner, b)
        if pts.isEmpty { pts.append(Vec3(b.x, b.y, zone(b))) }
        return simplify(pts)
    }

    /// Drops points that lie on a straight line between their neighbours.
    static func simplify(_ p: [Vec3]) -> [Vec3] {
        guard p.count > 2 else { return p }
        var out = [p[0]]
        for i in 1..<(p.count - 1) {
            let a = out.last!, b = p[i], c = p[i + 1]
            let ab = (b - a), bc = (c - b)
            if ab.length < 1 { continue }
            if ab.normalized.cross(bc.normalized).length > 1e-4 { out.append(b) }
        }
        out.append(p[p.count - 1])
        return out
    }

    static func insert(_ path: [Vec3], _ role: CableSpec.Role, _ circuit: String, into b: inout TransactionBuilder, lengths: inout [String: Double]) {
        var clean: [Vec3] = []
        for p in path where clean.last.map({ $0.distance(to: p) > 1 }) ?? true { clean.append(p) }
        guard clean.count >= 2 else { return }
        let spec = CableSpec(path: clean, role: role, circuit: circuit)
        lengths[circuit, default: 0] += spec.length
        b.insert(Entity(name: "\(circuit) – \(role.title.lowercased())", content: .parametric(.cable(spec))))
    }
}
