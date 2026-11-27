import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender
import Foundation

/// Fusion-style sketching: click points to draw lines that get horizontal/vertical
/// constraints automatically, type a length to dimension the last line, and the sketch
/// is re-solved after every change. Walls follow the sketch when auto walls is on.
@MainActor
public final class SketchTool: Tool {
    public let id = ToolID.sketch
    private var anchor: Vec3?
    private var lastSnap: Snap?
    private var lastLine: UUID?
    /// The point the current chain starts from, once it exists in the sketch.
    private var anchorPoint: UUID?
    /// The line the chain's first point was placed on, if any (typed values become a distance from its nearest corner).
    private var anchorLine: UUID?

    public init() {}

    public func activate(_ env: ToolEnvironment) {
        env.status = "Klikk punkter for å skisse. Skriv inn en lengde for å målsette siste linje. Enter avslutter kjeden."
    }
    public func deactivate(_ env: ToolEnvironment) { anchor = nil }

    /// The level's sketch entity, created on demand.
    public static func sketchEntity(_ env: ToolEnvironment, create: Bool) -> Entity? {
        let z = env.activeLevel.elevation
        if let e = env.model.children(of: env.context).first(where: { e in
            guard let s = e.content.sketch else { return false }
            return abs(env.model.worldTransform(of: e.id).apply(toPoint: Vec3(0, 0, s.baseZ)).z - z) <= 50
        }) { return e }
        guard create else { return nil }
        let d = env.defaults
        let sketch = Sketch2D(baseZ: env.toLocal(Vec3(0, 0, z)).z, wallThickness: d.wallThickness, wallHeight: d.wallHeight, wallsAreExterior: d.wallType == .exterior)
        let entity = Entity(name: "Skisse \(env.activeLevel.name)", content: .parametric(.sketch(sketch)))
        let ctx = env.context
        env.document.perform("Sketch") { tx in tx.insert(entity, parent: ctx) }
        return env.model[entity.id]
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: anchor)
            lastSnap = snap
            env.setOverlay { o in
                env.drawSnap(snap, into: &o)
                if let a = anchor {
                    let p = Vec3(snap.point.x, snap.point.y, a.z)
                    o.lines.append(RenderOverlay.Line(a, p, color: SIMD4(0.15, 0.45, 0.9, 1), width: 2))
                    o.points.append(RenderOverlay.Point(a, color: SIMD4(0.15, 0.45, 0.9, 1), size: 6))
                }
            }
            if let a = anchor {
                let d = Vec2(snap.point.x - a.x, snap.point.y - a.y)
                let auto = abs(d.y) < 0.08 * d.length ? " (horisontal)" : (abs(d.x) < 0.08 * d.length ? " (vertikal)" : "")
                env.valueHint = "Lengde " + LengthFormatter.string(d.length) + auto
            } else {
                env.valueHint = snap.label
            }
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: anchor)
            var p = snap.point
            p.z = env.activeLevel.elevation
            if let a = anchor {
                addLine(env, from: a, to: p)
            } else {
                startChain(env, at: p)
            }
        case .typed(let text):
            guard let value = LengthFormatter.parse(text), value > 0 else { return }
            if let a = anchor, lastLine == nil, let line = anchorLine, let point = anchorPoint {
                // First point sits on an existing line: the value is its distance from the nearest corner.
                guard let entity = SketchTool.sketchEntity(env, create: false), var sketch = entity.content.sketch,
                      let corner = sketch.nearestEndpoint(of: line, to: env.toLocal(a).xy) else { return }
                sketch.setDistance(from: corner, to: point, value)
                commit(env, entity: entity, sketch: sketch, name: "Sketch distance")
                if let p = env.model[entity.id]?.content.sketch?.position(point) { anchor = env.toWorld(Vec3(p.x, p.y, sketch.baseZ)) }
            } else if let a = anchor, let s = lastSnap {
                // Dimension a line that has not been clicked yet: create it along the current direction.
                let d = Vec3(s.point.x - a.x, s.point.y - a.y, 0)
                guard !d.isZeroLength else { return }
                addLine(env, from: a, to: a + d.normalized * value, length: value)
            } else if let line = lastLine {
                setLength(env, line: line, value: value)
            }
        case .key(.enter, _), .key(.escape, _):
            endChain(env)
            env.status = "Klikk punkter for å skisse. Enter avslutter kjeden."
        default:
            break
        }
    }

    /// Tolerance for "this click meant that line": half a wall plus a little.
    private func onLineTolerance(_ sketch: Sketch2D) -> Double { sketch.wallThickness / 2 + 20 }

    private func startChain(_ env: ToolEnvironment, at p: Vec3) {
        anchor = p
        anchorLine = nil
        anchorPoint = nil
        lastLine = nil
        // Place the point now so it can be constrained to an existing line and dimensioned.
        if let entity = SketchTool.sketchEntity(env, create: false), var sketch = entity.content.sketch {
            let id = sketch.addPoint(env.toLocal(p).xy)
            if let line = sketch.constrainToLine(point: id, tolerance: onLineTolerance(sketch)) {
                anchorLine = line
                anchorPoint = id
                let q = sketch.position(id)
                anchor = env.toWorld(Vec3(q.x, q.y, sketch.baseZ))
                env.document.perform("Sketch point") { tx in tx.setContent(entity.id, .parametric(.sketch(sketch))) }
                env.status = "Punktet ligger på linjen. Skriv inn avstand fra nærmeste hjørne, eller klikk neste punkt."
                return
            }
        }
        env.status = "Klikk neste punkt, eller skriv inn en lengde."
    }

    private func endChain(_ env: ToolEnvironment) {
        anchor = nil
        lastLine = nil
        anchorLine = nil
        anchorPoint = nil
        env.clearOverlay()
        if let entity = SketchTool.sketchEntity(env, create: false), var sketch = entity.content.sketch {
            let before = sketch.points.count
            sketch.pruneUnusedPoints()
            if sketch.points.count != before { env.document.perform("Sketch") { tx in tx.setContent(entity.id, .parametric(.sketch(sketch))) } }
        }
    }

    private func addLine(_ env: ToolEnvironment, from a: Vec3, to b: Vec3, length: Double? = nil) {
        guard let entity = SketchTool.sketchEntity(env, create: true), var sketch = entity.content.sketch else { return }
        let la = env.toLocal(a).xy, lb = env.toLocal(b).xy
        guard la.distance(to: lb) > 1 else { return }
        let id = sketch.addLine(from: la, to: lb)
        if sketch.points.count == 2, let first = sketch.points.first { sketch.points[0] = Sketch2D.Point(id: first.id, position: first.position, fixed: true) }
        if let length { sketch.setLength(id, length) }
        // An endpoint dropped onto another line stays on it (T-junctions for partitions).
        if length == nil, let l = sketch.line(id) { sketch.constrainToLine(point: l.b, tolerance: onLineTolerance(sketch)) }
        lastLine = id
        anchorLine = nil
        commit(env, entity: entity, sketch: sketch, name: "Sketch line")
        env.status = "Klikk neste punkt, skriv inn en lengde for siste linje, Enter avslutter."
    }

    private func setLength(_ env: ToolEnvironment, line: UUID, value: Double) {
        guard let entity = SketchTool.sketchEntity(env, create: false), var sketch = entity.content.sketch else { return }
        sketch.setLength(line, value)
        commit(env, entity: entity, sketch: sketch, name: "Sketch length")
    }

    private func commit(_ env: ToolEnvironment, entity: Entity, sketch: Sketch2D, name: String) {
        let solved = SketchSolver.solve(sketch)
        env.document.perform(name) { tx in
            tx.setContent(entity.id, .parametric(.sketch(solved.sketch)))
            if env.defaults.sketchAutoWalls { SketchWalls.regenerate(in: &tx, sketchEntity: entity.id, sketch: solved.sketch) }
        }
        if !solved.converged { env.status = "Skissen kunne ikke løses helt (avvik \(Int(solved.maxResidual)) mm). Fjern eller endre en betingelse." }
        // Keep the anchor on the solved position of the last point.
        if let lastLine, let l = solved.sketch.line(lastLine) {
            let p = solved.sketch.position(l.b)
            anchor = env.toWorld(Vec3(p.x, p.y, solved.sketch.baseZ))
        }
    }
}

/// Keeps a sketch entity's child walls in step with the sketch.
@MainActor
public enum SketchWalls {
    public static func regenerate(in tx: inout TransactionBuilder, sketchEntity: EntityID, sketch: Sketch2D) {
        let model = tx.model
        let existing = model.children(of: sketchEntity).filter { $0.content.wall != nil }
        // Openings keyed by the sketch line they sat on.
        var openingsByLine: [UUID: [WallOpening]] = [:]
        var namesByLine: [UUID: String] = [:]
        for e in existing {
            guard let w = e.content.wall, let ids = w.sketchLines else { continue }
            for o in w.openings where o.segment < ids.count {
                var copy = o
                copy.segment = 0
                openingsByLine[ids[o.segment], default: []].append(copy)
            }
            if let first = ids.first { namesByLine[first] = e.name }
        }
        for e in existing { tx.remove(e.id) }
        for (i, var spec) in SketchGenerator.walls(from: sketch).enumerated() {
            if let ids = spec.sketchLines {
                for (seg, lineID) in ids.enumerated() {
                    for o in openingsByLine[lineID] ?? [] {
                        var copy = o
                        copy.segment = seg
                        copy.offset = min(max(copy.offset, 0), max(0, spec.segmentLength(seg) - copy.width))
                        spec.openings.append(copy)
                    }
                }
            }
            let name = spec.sketchLines?.first.flatMap { namesByLine[$0] } ?? "Vegg fra skisse \(i + 1)"
            tx.insert(Entity(name: name, content: .parametric(.wall(spec))), parent: sketchEntity)
        }
    }

    /// Re-solves a sketch entity and regenerates its walls (used by the inspector).
    public static func update(_ env: ToolEnvironment, entity: EntityID, _ body: (inout Sketch2D) -> Void) {
        guard var sketch = env.model[entity]?.content.sketch else { return }
        body(&sketch)
        let solved = SketchSolver.solve(sketch)
        env.document.perform("Sketch") { tx in
            tx.setContent(entity, .parametric(.sketch(solved.sketch)))
            if env.defaults.sketchAutoWalls { regenerate(in: &tx, sketchEntity: entity, sketch: solved.sketch) }
        }
    }
}
