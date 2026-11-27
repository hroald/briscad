import AppKit
import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import MetalKit
import SwiftUI

/// The 3D viewport. Camera lives in the renderer and is driven directly by AppKit
/// events; document and selection flow in from SwiftUI as plain values.
struct ViewportView: NSViewRepresentable {
    var model: Model
    var generation: Int
    var selection: Set<EntityID>
    var hover: EntityID?
    var isPerspective: Bool
    var frameAllRequest: Int

    var onPick: (Model.Hit?, NSEvent.ModifierFlags) -> Void
    var onHover: (EntityID?) -> Void
    var onDelete: () -> Void
    var onArrow: (Vec3) -> Void
    var onDoubleClickGround: (Vec3) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ViewportMetalView {
        let view = ViewportMetalView(frame: .zero)
        if let renderer = try? Renderer() {
            renderer.configure(view)
            context.coordinator.renderer = renderer
            view.renderer = renderer
        }
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ view: ViewportMetalView, context: Context) {
        let c = context.coordinator
        c.model = model
        c.onPick = onPick
        c.onHover = onHover
        c.onDelete = onDelete
        c.onArrow = onArrow
        c.onDoubleClickGround = onDoubleClickGround
        guard let renderer = c.renderer else { return }
        renderer.update(model: model, generation: generation)
        renderer.selection = selection
        renderer.hover = hover
        renderer.camera.isPerspective = isPerspective
        let bounds = model.bounds
        if frameAllRequest != c.lastFrameAllRequest {
            c.lastFrameAllRequest = frameAllRequest
            renderer.camera.frame(bounds, aspect: renderer.aspect)
        } else if !c.hasFramedInitially, !bounds.isEmpty, renderer.viewportSize.x > 1 {
            // First time a non-empty model is shown: frame it.
            c.hasFramedInitially = true
            renderer.camera.frame(bounds, aspect: renderer.aspect)
        }
        view.needsDisplay = true
    }

    @MainActor
    final class Coordinator {
        var renderer: Renderer?
        var model = Model()
        var lastFrameAllRequest = 0
        var hasFramedInitially = false
        var onPick: (Model.Hit?, NSEvent.ModifierFlags) -> Void = { _, _ in }
        var onHover: (EntityID?) -> Void = { _ in }
        var onDelete: () -> Void = {}
        var onArrow: (Vec3) -> Void = { _ in }
        var onDoubleClickGround: (Vec3) -> Void = { _ in }
    }
}

final class ViewportMetalView: MTKView {
    weak var renderer: Renderer?
    weak var coordinator: ViewportView.Coordinator?

    private var dragStart: CGPoint = .zero
    private var didDrag = false
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    private func viewPoint(_ event: NSEvent) -> Vec2 {
        let p = convert(event.locationInWindow, from: nil)
        return Vec2(p.x, p.y)
    }

    private func ray(_ event: NSEvent) -> Ray? {
        renderer?.ray(at: viewPoint(event))
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragStart = convert(event.locationInWindow, from: nil)
        didDrag = false
        if event.clickCount == 2, let r = ray(event), let c = coordinator {
            if c.model.pick(r) == nil, let g = renderer?.groundPoint(r) {
                c.onDoubleClickGround(g)
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        didDrag = true
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) {
            pan(event)
        } else {
            orbit(event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard !didDrag, event.clickCount == 1, let c = coordinator else { return }
        let hit = ray(event).flatMap { c.model.pick($0) }
        c.onPick(hit, event.modifierFlags)
    }

    override func rightMouseDown(with event: NSEvent) { dragStart = convert(event.locationInWindow, from: nil) }
    override func rightMouseDragged(with event: NSEvent) { pan(event) }
    override func otherMouseDown(with event: NSEvent) { dragStart = convert(event.locationInWindow, from: nil) }
    override func otherMouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { pan(event) } else { orbit(event) }
    }

    override func mouseMoved(with event: NSEvent) {
        guard let c = coordinator else { return }
        let hit = ray(event).flatMap { c.model.pick($0) }
        c.onHover(hit?.entity)
    }

    override func mouseExited(with event: NSEvent) {
        coordinator?.onHover(nil)
    }

    private func orbit(_ event: NSEvent) {
        guard let r = renderer else { return }
        r.camera.orbit(deltaYaw: Double(event.deltaX) * 0.008, deltaPitch: Double(event.deltaY) * 0.008)
        needsDisplay = true
    }

    private func pan(_ event: NSEvent) {
        guard let r = renderer else { return }
        r.camera.pan(dx: Double(event.deltaX), dy: Double(-event.deltaY), viewportHeight: r.viewportSize.y)
        needsDisplay = true
    }

    // MARK: Scroll and gestures

    override func scrollWheel(with event: NSEvent) {
        guard let r = renderer else { return }
        if event.modifierFlags.contains(.shift) {
            r.camera.pan(dx: Double(event.scrollingDeltaX), dy: Double(-event.scrollingDeltaY), viewportHeight: r.viewportSize.y)
        } else {
            let delta = Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.004 : 0.08)
            let anchor = ray(event).flatMap { r.groundPoint($0) }
            r.camera.zoom(factor: 1 + delta, anchor: anchor)
        }
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        guard let r = renderer else { return }
        let anchor = ray(event).flatMap { r.groundPoint($0) }
        r.camera.zoom(factor: 1 + Double(event.magnification), anchor: anchor)
        needsDisplay = true
    }

    override func rotate(with event: NSEvent) {
        guard let r = renderer else { return }
        r.camera.orbit(deltaYaw: -Double(event.rotation) * .pi / 180, deltaPitch: 0)
        needsDisplay = true
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let c = coordinator else { return super.keyDown(with: event) }
        let step: Double = event.modifierFlags.contains(.shift) ? 100 : 10
        let vertical = event.modifierFlags.contains(.option)
        switch event.keyCode {
        case 51, 117: c.onDelete()                                   // delete, forward delete
        case 123: c.onArrow(Vec3(-step, 0, 0))                       // left
        case 124: c.onArrow(Vec3(step, 0, 0))                        // right
        case 126: c.onArrow(vertical ? Vec3(0, 0, step) : Vec3(0, step, 0))    // up
        case 125: c.onArrow(vertical ? Vec3(0, 0, -step) : Vec3(0, -step, 0))  // down
        default: super.keyDown(with: event)
        }
    }
}
