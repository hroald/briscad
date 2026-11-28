import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

func debugHeadroom(_ model: Model) {
    for e in model.allEntities {
        guard let stair = e.content.stair else { continue }
        let out = StairGenerator.generate(stair)
        let world = model.worldTransform(of: e.id)
        for (i, tread) in out.treads.enumerated() {
            let c = tread.polygon.outer.reduce(Vec2.zero, +) / Double(max(1, tread.polygon.outer.count))
            let p = world.apply(toPoint: Vec3(c.x, c.y, tread.top + 5))
            if let hit = model.pick(Ray(origin: p, direction: Vec3(0, 0, 1)), where: { $0.id != e.id && $0.content.dimension == nil && $0.content.sketch == nil }) {
                print("\(e.name) tread \(i) at (\(Int(p.x)),\(Int(p.y)),\(Int(p.z))): \(Int(hit.t)) → \(model.entities[hit.entity]!.name)")
            }
        }
    }
}

func debugStairExtent(_ model: Model) {
    for e in model.allEntities {
        guard let s = e.content.stair else { continue }
        let out = StairGenerator.generate(s)
        for (i, t) in out.treads.enumerated() {
            let ys = t.polygon.outer.map(\.y), xs = t.polygon.outer.map(\.x)
            print("\(e.name) \(i) top \(Int(t.top)) x \(Int(xs.min()!))–\(Int(xs.max()!)) y \(Int(ys.min()!))–\(Int(ys.max()!))")
        }
    }
}

func debugBalusters(_ model: Model) {
    for e in model.allEntities {
        guard let s = e.content.stair else { continue }
        let out = StairGenerator.generate(s)
        var noGuard = s; noGuard.guards = []
        print("\(e.name): balusters \(out.balusterCount) (without guards \(StairGenerator.generate(noGuard).balusterCount)), guards \(s.guards.count)")
        for g in s.guards { let xs = g.map(\.x), ys = g.map(\.y); print("   guard x \(Int(xs.min()!))–\(Int(xs.max()!)) y \(Int(ys.min()!))–\(Int(ys.max()!))") }
    }
}
