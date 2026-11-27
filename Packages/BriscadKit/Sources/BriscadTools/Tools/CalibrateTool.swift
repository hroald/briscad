import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import Foundation

/// Scales the selected underlay: click two points on it, type the real distance.
@MainActor
public final class CalibrateTool: Tool {
    public let id = ToolID.calibrate
    private var first: Vec3?
    private var second: Vec3?
    private var lastSnap: Snap?

    public init() {}

    public func activate(_ env: ToolEnvironment) {
        if underlay(env) == nil { env.status = "Velg et underlag først, og klikk så to punkter på det." }
        else { env.status = "Klikk første punkt på en kjent avstand i underlaget." }
    }
    public func deactivate(_ env: ToolEnvironment) { first = nil; second = nil }

    private func underlay(_ env: ToolEnvironment) -> Entity? {
        for item in env.selection { if case .entity(let id) = item, let e = env.model[id], e.content.image != nil { return e } }
        return env.model.allEntities.first { $0.content.image != nil }
    }

    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        switch event {
        case .move(let input), .drag(let input):
            let snap = Inference.snap(input, in: env, anchor: first)
            lastSnap = snap
            env.setOverlay { o in
                env.drawSnap(snap, into: &o)
                if let a = first {
                    o.lines.append(RenderOverlay.Line(a, second ?? snap.point, color: SIMD4(0.9, 0.3, 0.1, 1), width: 2))
                    o.points.append(RenderOverlay.Point(a, color: SIMD4(0.9, 0.3, 0.1, 1), size: 7))
                }
                if let b = second { o.points.append(RenderOverlay.Point(b, color: SIMD4(0.9, 0.3, 0.1, 1), size: 7)) }
            }
            if let a = first, second == nil { env.valueHint = "Målt i underlaget: " + LengthFormatter.string(a.distance(to: snap.point)) }
        case .up(let input):
            let snap = lastSnap ?? Inference.snap(input, in: env, anchor: first)
            if first == nil {
                first = snap.point
                env.status = "Klikk andre punkt."
            } else if second == nil {
                second = snap.point
                env.status = "Skriv inn den virkelige avstanden mellom punktene og trykk Enter."
                env.valueHint = "Målt i underlaget: " + LengthFormatter.string(first!.distance(to: second!))
            }
        case .typed(let text):
            guard let a = first, let b = second, let real = LengthFormatter.parse(text), real > 0, let e = underlay(env) else { return }
            let measured = a.distance(to: b)
            guard measured > Tolerance.length else { return }
            let factor = real / measured
            // Scale the underlay about the first point so that point stays put.
            let parentWorld = e.parent.map { env.model.worldTransform(of: $0) } ?? .identity
            let aLocal = parentWorld.inverse.apply(toPoint: a)
            let scale = Transform.translation(aLocal) * Transform.scale(Vec3(factor, factor, 1)) * Transform.translation(-aLocal)
            var img = e.content.image!
            img.width *= factor
            img.height *= factor
            let t = e.transform
            // Keep the entity unscaled: move its origin so the image's first point stays fixed.
            let originWorld = scale.apply(toPoint: t.translation)
            var newT = t
            newT.translation = originWorld
            env.document.perform("Calibrate underlay") { tx in
                tx.setContent(e.id, .image(img))
                tx.setTransform(e.id, newT)
            }
            first = nil
            second = nil
            env.clearOverlay()
            env.status = "Underlaget skalert med faktor \(String(format: "%.3f", factor)). Klikk to punkter for å kalibrere på nytt."
        case .key(.escape, _):
            first = nil
            second = nil
            env.clearOverlay()
        default:
            break
        }
    }
}

/// Creates an underlay entity on the active level from image data.
@MainActor
public enum UnderlayImport {
    /// `pixelSize` of the image; `millimetresPerPixel` initial scale (e.g. 1:100 at 150 dpi).
    public static func add(imageData: Data, name: String, pixelWidth: Int, pixelHeight: Int, millimetresPerPixel: Double, to env: ToolEnvironment) {
        let asset = "\(UUID().uuidString.prefix(8))-\(name)"
        let img = ImageUnderlay(asset: asset, width: Double(pixelWidth) * millimetresPerPixel, height: Double(pixelHeight) * millimetresPerPixel,
                                opacity: 0.7, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        let entity = Entity(name: "Underlag \(name)", transform: .translation(Vec3(0, 0, env.activeLevel.elevation)), content: .image(img))
        let ctx = env.context
        env.document.perform("Import underlay") { tx in
            tx.setAsset(asset, imageData)
            tx.insert(entity, parent: ctx)
        }
        env.selection = [.entity(entity.id)]
        env.setTool(.calibrate)
    }
}
