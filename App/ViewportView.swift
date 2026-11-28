import AppKit
import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadRender
import BriscadTools
import MetalKit
import SwiftUI

/// The 3D viewport. The camera lives in the renderer and is driven directly by AppKit
/// events; tool events are forwarded to the `ToolEnvironment`.
struct ViewportView: NSViewRepresentable {
    let env: ToolEnvironment
    let editor: EditorState
    var model: Model
    var generation: Int
    var selectedEntities: Set<EntityID>
    var overlay: RenderOverlay
    var isPerspective: Bool
    var frameAllRequest: Int
    var planViewRequest: Int
    var clipZ: Double?
    var textures = true
    var showGlass = true
    var showDoors = true
    var systemColors = true
    var renderMode: RenderStyle.Mode = .shadedWithEdges
    var shadows = false
    var sectionPlane: SectionPlane?

    func makeCoordinator() -> Coordinator { Coordinator(env: env, editor: editor) }

    func makeNSView(context: Context) -> ViewportMetalView {
        let view = ViewportMetalView(frame: .zero)
        let made: Renderer?
        do { made = try Renderer() } catch {
            FileHandle.standardError.write(Data("Briscad: renderer failed: \(error)\n".utf8))
            made = nil
        }
        if let renderer = made {
            renderer.configure(view)
            context.coordinator.renderer = renderer
            view.renderer = renderer
            // The renderer may frame the model during its draw; keep the environment's
            // camera in step so labels and inference use the camera that was drawn.
            let coordinator = context.coordinator
            renderer.onCameraChanged = { [weak coordinator] in coordinator?.syncCamera() }
        }
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ view: ViewportMetalView, context: Context) {
        let c = context.coordinator
        guard let renderer = c.renderer else { return }
        renderer.selectedEntities = selectedEntities
        renderer.overlay = overlay
        if let cam = env.pendingCamera {
            renderer.camera = cam
            c.hasFramedInitially = true   // an explicit camera must not be replaced by the first framing
            // State changes are deferred: this runs inside SwiftUI's update.
            DispatchQueue.main.async {
                env.pendingCamera = nil
                editor.isPerspective = cam.isPerspective
            }
        }
        renderer.clipZ = clipZ
        renderer.style.textures = textures
        renderer.style.showGlass = showGlass
        renderer.style.showDoors = showDoors
        renderer.style.systemColors = systemColors
        renderer.style.mode = renderMode
        renderer.style.shadows = shadows
        renderer.sectionPlane = sectionPlane.map { (point: $0.point, normal: $0.normal) }
        renderer.camera.isPerspective = isPerspective
        renderer.prepare(model: model, generation: generation)
        let bounds = model.bounds
        if planViewRequest != c.lastPlanViewRequest {
            c.lastPlanViewRequest = planViewRequest
            renderer.camera.isPerspective = false
            renderer.camera.eyeLevel = false
            renderer.camera.fovY = 40 * .pi / 180
            renderer.camera.yaw = 0
            renderer.camera.pitch = .pi / 2 - 0.0005
            renderer.pendingFrame = bounds
            DispatchQueue.main.async {
                editor.isPerspective = false
                env.interiorView = true
            }
        }
        if frameAllRequest != c.lastFrameAllRequest {
            c.lastFrameAllRequest = frameAllRequest
            renderer.camera.eyeLevel = false
            renderer.camera.fovY = 40 * .pi / 180
            renderer.pendingFrame = bounds
        } else if !c.hasFramedInitially, !bounds.isEmpty {
            c.hasFramedInitially = true
            renderer.pendingFrame = bounds
        }
        DispatchQueue.main.async { c.syncCamera() }
        view.needsDisplay = true
    }

    @MainActor
    final class Coordinator {
        let env: ToolEnvironment
        let editor: EditorState
        var renderer: Renderer?
        var lastFrameAllRequest = 0
        var lastPlanViewRequest = 0
        var hasFramedInitially = false

        init(env: ToolEnvironment, editor: EditorState) {
            self.env = env
            self.editor = editor
        }

        func syncCamera() {
            guard let r = renderer else { return }
            if env.camera != r.camera { env.camera = r.camera }
            if env.viewportSize != r.viewportSize { env.viewportSize = r.viewportSize }
        }
    }
}

final class ViewportMetalView: MTKView {
    weak var renderer: Renderer?
    weak var coordinator: ViewportView.Coordinator?

    private var dragStart: CGPoint = .zero
    private var didDrag = false
    private var navigating = false
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    // MARK: Smooth walking (eye level, arrow keys)

    private var heldKeys: Set<UInt16> = []
    private var runFlag = false
    private var walkSpeed = 0.0     // mm/s
    private var turnSpeed = 0.0     // rad/s
    private var walkTimer: Timer?
    private var lastTick: CFTimeInterval = 0

    private func startWalkLoop() {
        guard walkTimer == nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.walkTick() }
        }
        RunLoop.main.add(t, forMode: .common)
        walkTimer = t
    }

    private func stopWalkLoop() {
        walkTimer?.invalidate()
        walkTimer = nil
        walkSpeed = 0
        turnSpeed = 0
    }

    private func walkTick() {
        guard let r = renderer, r.camera.eyeLevel else { heldKeys = []; stopWalkLoop(); return }
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastTick)
        lastTick = now
        let fwd = (heldKeys.contains(126) ? 1.0 : 0) - (heldKeys.contains(125) ? 1.0 : 0)
        let turn = (heldKeys.contains(124) ? 1.0 : 0) - (heldKeys.contains(123) ? 1.0 : 0)
        let targetWalk = fwd * (runFlag ? 2800 : 1300)          // a calm walking pace
        let targetTurn = turn * (55 * Double.pi / 180)          // 55°/s
        // Exponential easing (about 0.25 s to full speed and to a stop).
        let k = 1 - exp(-dt / 0.12)
        walkSpeed += (targetWalk - walkSpeed) * k
        turnSpeed += (targetTurn - turnSpeed) * k
        if heldKeys.isEmpty, abs(walkSpeed) < 5, abs(turnSpeed) < 0.005 { stopWalkLoop(); return }
        if abs(walkSpeed) > 0.01 { r.camera.walk(walkSpeed * dt) }
        if abs(turnSpeed) > 1e-5 { r.camera.lookAround(deltaYaw: turnSpeed * dt, deltaPitch: 0) }
        coordinator?.syncCamera()
        needsDisplay = true
    }

    override func keyUp(with event: NSEvent) {
        if heldKeys.remove(event.keyCode) != nil { runFlag = event.modifierFlags.contains(.shift); return }
        super.keyUp(with: event)
    }

    override func resignFirstResponder() -> Bool {
        heldKeys = []
        return super.resignFirstResponder()
    }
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

    private func modifiers(_ event: NSEvent) -> Modifiers {
        var m: Modifiers = []
        if event.modifierFlags.contains(.shift) { m.insert(.shift) }
        if event.modifierFlags.contains(.option) { m.insert(.option) }
        if event.modifierFlags.contains(.command) { m.insert(.command) }
        if event.modifierFlags.contains(.control) { m.insert(.control) }
        return m
    }

    private func toolInput(_ event: NSEvent) -> ToolInput? {
        guard let r = renderer else { return nil }
        coordinator?.syncCamera()
        let p = viewPoint(event)
        return ToolInput(screen: p, ray: r.ray(at: p), modifiers: modifiers(event))
    }

    private func send(_ event: ToolEvent) {
        coordinator?.env.handle(event)
        needsDisplay = true
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragStart = convert(event.locationInWindow, from: nil)
        didDrag = false
        let flags = event.modifierFlags
        navigating = flags.contains(.option) || flags.contains(.control)
        guard !navigating, let input = toolInput(event) else { return }
        if event.clickCount == 2 {
            send(.doubleClick(input))
        } else {
            send(.down(input))
        }
    }

    /// Select and orbit tools orbit on a plain drag; shift-drag with the select tool
    /// box-selects. Other tools get the drag.
    private var dragOrbits: Bool {
        guard let tool = coordinator?.env.activeToolID else { return false }
        if coordinator?.env.toolCapturesDrag == true { return false }
        if tool == .orbit { return true }
        // At eye level the eye-level tool's drag looks around; a click moves the person.
        if tool == .eyeLevel { return coordinator?.renderer?.camera.eyeLevel ?? false }
        if tool == .select { return !NSEvent.modifierFlags.contains(.shift) }
        return false
    }

    override func mouseDragged(with event: NSEvent) {
        didDrag = true
        if navigating {
            if event.modifierFlags.contains(.option) { pan(event) } else { orbit(event) }
            return
        }
        if dragOrbits {
            orbit(event)
            return
        }
        if let input = toolInput(event) { send(.drag(input)) }
    }

    override func mouseUp(with event: NSEvent) {
        if navigating { navigating = false; return }
        if didDrag, dragOrbits { return }
        guard event.clickCount <= 1, let input = toolInput(event) else { return }
        send(.up(input))
    }

    override func rightMouseDown(with event: NSEvent) { dragStart = convert(event.locationInWindow, from: nil) }
    override func rightMouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { pan(event) } else { orbit(event) }
    }
    override func otherMouseDown(with event: NSEvent) { dragStart = convert(event.locationInWindow, from: nil) }
    override func otherMouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { pan(event) } else { orbit(event) }
    }

    override func mouseMoved(with event: NSEvent) {
        guard let input = toolInput(event) else { return }
        send(.move(input))
    }

    override func mouseExited(with event: NSEvent) {
        coordinator?.env.hover = nil
    }

    private func orbit(_ event: NSEvent) {
        guard let r = renderer else { return }
        r.camera.orbit(deltaYaw: Double(event.deltaX) * 0.008, deltaPitch: Double(event.deltaY) * 0.008)
        coordinator?.syncCamera()
        needsDisplay = true
    }

    private func pan(_ event: NSEvent) {
        guard let r = renderer else { return }
        r.camera.pan(dx: Double(event.deltaX), dy: Double(-event.deltaY), viewportHeight: r.viewportSize.y)
        coordinator?.syncCamera()
        needsDisplay = true
    }

    // MARK: Scroll and gestures

    override func scrollWheel(with event: NSEvent) {
        guard let r = renderer else { return }
        if event.modifierFlags.contains(.control) {
            // Trackpad orbit: control + two-finger scroll.
            r.camera.orbit(deltaYaw: Double(event.scrollingDeltaX) * 0.01, deltaPitch: Double(event.scrollingDeltaY) * 0.01)
            coordinator?.syncCamera()
            needsDisplay = true
            return
        }
        if event.modifierFlags.contains(.shift) {
            r.camera.pan(dx: Double(event.scrollingDeltaX), dy: Double(-event.scrollingDeltaY), viewportHeight: r.viewportSize.y)
        } else {
            let delta = Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.004 : 0.08)
            if r.camera.eyeLevel {
                r.camera.walk(delta * 2500)
            } else {
                let anchor = r.groundPoint(r.ray(at: viewPoint(event)))
                r.camera.zoom(factor: 1 + delta, anchor: anchor)
            }
        }
        coordinator?.syncCamera()
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        guard let r = renderer else { return }
        if r.camera.eyeLevel {
            r.camera.walk(Double(event.magnification) * 2500)
        } else {
            let anchor = r.groundPoint(r.ray(at: viewPoint(event)))
            r.camera.zoom(factor: 1 + Double(event.magnification), anchor: anchor)
        }
        coordinator?.syncCamera()
        needsDisplay = true
    }

    override func rotate(with event: NSEvent) {
        guard let r = renderer else { return }
        r.camera.orbit(deltaYaw: -Double(event.rotation) * .pi / 180, deltaPitch: 0)
        coordinator?.syncCamera()
        needsDisplay = true
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let c = coordinator else { return super.keyDown(with: event) }
        let env = c.env
        let editor = c.editor
        let mods = modifiers(event)
        // At eye level the arrow keys walk and turn, whatever the tool.
        if let r = renderer, r.camera.eyeLevel, editor.vcbText.isEmpty, [123, 124, 125, 126].contains(event.keyCode) {
            // Held keys set a target speed; a per-frame loop eases towards it, so walking and
            // turning glide instead of jumping with the key repeat.
            heldKeys.insert(event.keyCode)
            runFlag = event.modifierFlags.contains(.shift)
            startWalkLoop()
            return
        }
        switch event.keyCode {
        case 53:  // escape
            if !editor.vcbText.isEmpty { editor.vcbText = "" } else { send(.key(.escape, mods)) }
            return
        case 51:  // delete
            if !editor.vcbText.isEmpty { editor.vcbText.removeLast() } else { send(.key(.delete, mods)) }
            return
        case 117: send(.key(.delete, mods)); return
        case 36, 76:  // return, enter
            if !editor.vcbText.isEmpty {
                let text = editor.vcbText
                editor.vcbText = ""
                send(.typed(text))
            } else {
                send(.key(.enter, mods))
            }
            return
        case 123: send(.key(.arrowLeft, mods)); return
        case 124: send(.key(.arrowRight, mods)); return
        case 126: send(.key(.arrowUp, mods)); return
        case 125: send(.key(.arrowDown, mods)); return
        default: break
        }
        guard let chars = event.charactersIgnoringModifiers, let ch = chars.first, !event.modifierFlags.contains(.command) else {
            return super.keyDown(with: event)
        }
        let vcbChars: Set<Character> = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ".", ",", ";", "-", "m", "c", "*", "/", " "]
        if !editor.vcbText.isEmpty, vcbChars.contains(ch) {
            editor.vcbText.append(ch)
            return
        }
        if ch.isNumber || ch == "-" || ch == "." {
            editor.vcbText.append(ch)
            return
        }
        if let tool = ToolID.allCases.first(where: { $0.shortcut == Character(ch.lowercased()) }) {
            env.setTool(tool)
            needsDisplay = true
            return
        }
        super.keyDown(with: event)
    }
}
