import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

/// Finds what already guards a stair's sides: walls, and boxes or tall cabinets at least
/// 1 m high, standing within reach of the stair at heights it passes. Their plan outlines go
/// into `StairSpec.guards` (stair-local) so balusters are left out along them.
public enum StairGuards {
    public static func guards(for stairID: EntityID, in model: Model) -> [[Vec2]] {
        guard let e = model[stairID], let spec = e.content.stair else { return [] }
        let world = model.worldTransform(of: stairID)
        let toLocal = world.inverse
        let z0 = world.apply(toPoint: Vec3(0, 0, spec.baseZ)).z, z1 = z0 + spec.totalRise
        var stairBox = BBox.empty
        for p in StairGenerator.generate(StairSpec(kind: spec.kind, origin: spec.origin, direction: spec.direction, turnsLeft: spec.turnsLeft,
                                                   baseZ: spec.baseZ, totalRise: spec.totalRise, width: spec.width, riserCount: spec.riserCount,
                                                   going: spec.going, firstFlightSteps: spec.firstFlightSteps, winderCount: spec.winderCount,
                                                   walkingLineOffset: spec.walkingLineOffset, flightGap: spec.flightGap,
                                                   secondFlightWidth: spec.secondFlightWidth)).footprint.flatMap(\.outer) {
            stairBox.expand(world.apply(toPoint: Vec3(p.x, p.y, 0)))
        }
        guard !stairBox.isEmpty else { return [] }
        func near(_ b: BBox) -> Bool {
            b.max.x >= stairBox.min.x - 200 && b.min.x <= stairBox.max.x + 200 && b.max.y >= stairBox.min.y - 200 && b.min.y <= stairBox.max.y + 200
                && b.max.z > z0 + 200 && b.min.z < z1
        }
        var out: [[Vec2]] = []
        for other in model.allEntities where other.id != stairID {
            let t = model.worldTransform(of: other.id)
            if let w = other.content.wall {
                let b = model.worldBounds(of: other.id)
                // Only walls that are full height along the stair guard it; a knee wall under
                // the stair (low or sloped top) leaves the side open above it.
                guard near(b), w.height >= 1500 else { continue }
                // One strip per wall segment (a closed wall's footprint outline would cover the
                // whole house), in stair-local coordinates.
                for i in 0..<w.segmentCount {
                    let (a, c) = w.segment(i)
                    let n = (c - a).normalized.perpendicular * (w.thickness / 2)
                    let ring = [a - n, c - n, c + n, a + n].map { t.apply(toPoint: Vec3($0.x, $0.y, w.baseZ)) }
                    out.append(ring.map { toLocal.apply(toPoint: $0).xy })
                }
                continue
            }
            if let r = other.content.railing, r.height >= 1800, r.largestOpening <= 100 {
                // A full-height slat wall or screen guards the side like a wall.
                for i in 0..<max(0, r.path.count - 1) {
                    let a = r.path[i], c = r.path[i + 1]
                    let n = (c - a).normalized.perpendicular * 40
                    let ring = [a - n, c - n, c + n, a + n].map { t.apply(toPoint: Vec3($0.x, $0.y, r.baseZ)) }
                    let bb = model.worldBounds(of: other.id)
                    if near(bb) { out.append(ring.map { toLocal.apply(toPoint: $0).xy }) }
                }
                continue
            }
            let tall: Bool
            switch other.content {
            case .box(let size): tall = size.z >= 1000
            case .parametric(.cabinet(let c)): tall = c.kind.isTall || c.kind == .wardrobe
            default: tall = false
            }
            guard tall else { continue }
            let b = model.worldBounds(of: other.id)
            guard near(b) else { continue }
            let ring = [Vec3(b.min.x, b.min.y, 0), Vec3(b.max.x, b.min.y, 0), Vec3(b.max.x, b.max.y, 0), Vec3(b.min.x, b.max.y, 0)]
            out.append(ring.map { toLocal.apply(toPoint: $0).xy })
        }
        return out
    }

    /// Recomputes the guards of every stair in a transaction.
    public static func update(_ tx: inout TransactionBuilder) {
        for e in tx.model.allEntities {
            guard var spec = e.content.stair else { continue }
            let g = guards(for: e.id, in: tx.model)
            if g != spec.guards {
                spec.guards = g
                tx.setContent(e.id, .parametric(.stair(spec)))
            }
        }
    }
}
