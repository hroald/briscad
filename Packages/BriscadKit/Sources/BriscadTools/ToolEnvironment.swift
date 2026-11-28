import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRender
import Foundation
import Observation
import simd

public enum ToolID: String, CaseIterable, Sendable, Identifiable {
    case select, orbit, line, rectangle, pushPull, move, rotate, eraser, paint, tape, wall, door, window, stair, cabinet, calibrate, sketch, eyeLevel, railing, sectionPlane
    case circle, arc, polygon, offset, followMe, scale, protractor, text
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .select: "Velg"
        case .orbit: "Roter visning"
        case .line: "Linje"
        case .rectangle: "Rektangel"
        case .pushPull: "Trykk/trekk"
        case .move: "Flytt"
        case .rotate: "Roter"
        case .eraser: "Visk ut"
        case .paint: "Mal"
        case .tape: "Målebånd"
        case .wall: "Vegg"
        case .door: "Dør"
        case .window: "Vindu"
        case .stair: "Trapp"
        case .cabinet: "Skap"
        case .calibrate: "Kalibrer"
        case .sketch: "Skisse"
        case .eyeLevel: "Øyehøyde"
        case .railing: "Rekkverk"
        case .sectionPlane: "Snittplan"
        case .circle: "Sirkel"
        case .arc: "Bue"
        case .polygon: "Mangekant"
        case .offset: "Forskyv"
        case .followMe: "Følg meg"
        case .scale: "Skaler"
        case .protractor: "Gradskive"
        case .text: "Tekst"
        }
    }

    /// Tools that create geometry or objects (top toolbar).
    public static let creationTools: [ToolID] = [.line, .rectangle, .circle, .arc, .polygon, .pushPull, .offset, .followMe, .wall, .door, .window, .stair, .railing, .cabinet, .sketch, .text, .calibrate]
    /// Navigation, measuring and editing tools (side bar).
    public static let sidebarTools: [ToolID] = [.select, .orbit, .eyeLevel, .tape, .protractor, .sectionPlane, .move, .rotate, .scale, .eraser, .paint]

    /// One-line description with the shortcut, for tooltips.
    public var help: String {
        let key = self == .select ? "mellomrom" : String(shortcut).uppercased()
        let text: String
        switch self {
        case .select: text = "Klikk velger, dra roterer visningen, shift-dra velger med boks, dobbeltklikk åpner en gruppe."
        case .orbit: text = "Dra roterer visningen, alt-dra panorerer, rull zoomer."
        case .line: text = "Tegn kanter punkt for punkt; et lukket omriss blir en flate. Skriv inn lengde."
        case .rectangle: text = "Tegn en rektangulær flate med to klikk. Skriv inn mål som 600;400."
        case .pushPull: text = "Dra en flate ut eller inn for å lage volum. Skriv inn avstand."
        case .move: text = "Flytt valgte objekter, flater eller punkter. Hold alt for å kopiere."
        case .rotate: text = "Roter det valgte om et punkt du klikker. Skriv inn vinkel."
        case .eraser: text = "Klikk eller dra over kanter og objekter for å slette dem."
        case .paint: text = "Sett farge på flater og objekter. Fargen velges i valglinjen."
        case .tape: text = "Mål mellom to punkter og lag målsetting i modellen."
        case .wall: text = "Tegn vegger langs en linje; type, tykkelse og høyde i valglinjen."
        case .door: text = "Klikk på en vegg for å sette inn en dør med valgt bredde og høyde."
        case .window: text = "Klikk på en vegg for å sette inn et vindu med valgt mål og brystning."
        case .stair: text = "Klikk start og retning for en trapp; type og bredde i valglinjen."
        case .cabinet: text = "Plasser kjøkkenskap med fronten mot deg; type og bredde i valglinjen."
        case .calibrate: text = "Skaler et bildeunderlag: klikk to punkter og skriv inn avstanden mellom dem."
        case .sketch: text = "Skisse med automatiske betingelser; skriv inn lengder, og veggene følger skissen."
        case .eyeLevel: text = "Klikk der en person står (dra for synsretning) for å se modellen i øyehøyde."
        case .railing: text = "Tegn et rekkverk punkt for punkt; høyde, utfylling og plassering i valglinjen."
        case .circle: text = "Klikk sentrum og et punkt på omkretsen; skriv radius, eller «32s» for antall sider."
        case .arc: text = "Klikk start og slutt, dra ut buen; skriv buehøyden."
        case .polygon: text = "Klikk sentrum og et hjørne; skriv radius, eller «8s» for antall sider."
        case .offset: text = "Klikk en flate og flytt innover eller utover for å tegne omrisset forskjøvet; skriv avstand."
        case .followMe: text = "Klikk et tverrsnitt (flate), så en kant eller flate som banen det skal følge."
        case .scale: text = "Skaler valgte objekter: fast punkt, referansepunkt, ny plassering; skriv faktor."
        case .protractor: text = "Mål vinkler og legg hjelpelinjer: sentrum, grunnlinje, vinkel; skriv grader."
        case .text: text = "Klikk og skriv en tekst i modellen; den kommer også med på plantegningen."
        case .sectionPlane: text = "Klikk en flate for å snitte modellen der; alt-klikk snur, skriv en avstand for å flytte snittet, Esc fjerner det."
        }
        return "\(title) (\(key)). \(text)"
    }

    public var shortcut: Character {
        switch self {
        case .select: " "
        case .orbit: "o"
        case .line: "l"
        case .rectangle: "r"
        case .pushPull: "p"
        case .move: "m"
        case .rotate: "x"
        case .eraser: "e"
        case .paint: "b"
        case .tape: "q"
        case .wall: "w"
        case .door: "d"
        case .window: "v"
        case .stair: "t"
        case .cabinet: "k"
        case .calibrate: "j"
        case .sketch: "s"
        case .eyeLevel: "h"
        case .railing: "ø"
        case .sectionPlane: "z"
        case .circle: "c"
        case .arc: "a"
        case .polygon: "g"
        case .offset: "f"
        case .followMe: "u"
        case .scale: "y"
        case .protractor: "n"
        case .text: "i"
        }
    }

    /// Drawing tools vs. building tools, for the toolbar.
    public var isArchitectural: Bool {
        switch self { case .wall, .door, .window, .stair, .cabinet, .sketch, .railing: true; default: false }
    }

    @MainActor func makeTool() -> Tool {
        switch self {
        case .select: SelectTool()
        case .orbit: OrbitTool()
        case .line: LineTool()
        case .rectangle: RectangleTool()
        case .pushPull: PushPullTool()
        case .move: MoveTool()
        case .rotate: RotateTool()
        case .eraser: EraserTool()
        case .paint: PaintTool()
        case .tape: TapeTool()
        case .wall: WallTool()
        case .door: OpeningTool(kind: .door)
        case .window: OpeningTool(kind: .window)
        case .stair: StairTool()
        case .cabinet: CabinetTool()
        case .calibrate: CalibrateTool()
        case .sketch: SketchTool()
        case .eyeLevel: EyeLevelTool()
        case .railing: RailingTool()
        case .sectionPlane: SectionPlaneTool()
        case .circle: CircleTool()
        case .arc: ArcTool()
        case .polygon: CircleTool(polygon: true)
        case .offset: OffsetTool()
        case .followMe: FollowMeTool()
        case .scale: ScaleTool()
        case .protractor: ProtractorTool()
        case .text: TextTool()
        }
    }
}

public enum WallType: String, Sendable, CaseIterable, Identifiable {
    case exterior, interior
    public var id: String { rawValue }
    public var title: String { self == .exterior ? "Yttervegg" : "Innervegg" }
}

/// Defaults for new building objects, editable from the UI.
public struct BuildingDefaults: Sendable, Equatable {
    public var wallType: WallType = .interior
    public var exteriorThickness: Double = 250
    public var interiorThickness: Double = 100
    public var wallHeight: Double = 2400
    public var wallJustification: WallSpec.Justification = .center
    public var doorHinge: WallOpening.Hinge = .left
    public var doorOpensToLeft = true
    public var stairWidth: Double = 900
    public var stairKind: StairSpec.Kind = .straight
    public var stairTurnsLeft = false
    public var cabinetKind: CabinetSpec.Kind = .base
    public var cabinetWidth: Double = 600
    public var paintColor: SIMD4<Float> = SIMD4(0.85, 0.80, 0.70, 1)
    /// Paint tool: material to apply (nil paints the colour instead).
    public var paintMaterial: String? = "oak-floor"
    /// Eye-level tool: the person's height; the eye sits 120 mm below the top of the head.
    public var personHeight: Double = 1800
    /// Sketch tool: regenerate walls from the sketch after every change.
    public var sketchAutoWalls = true
    /// Tape tool: create a dimension object instead of just measuring.
    public var circleSegments = 24
    public var polygonSides = 6
    public var railingHeight: Double = 1000
    public var railingInfill: RailingSpec.Infill = .balusters
    public var railingLocation: RailingSpec.Location = .gallery
    public var tapeCreatesDimension = true
    public var dimensionOffset: Double = 400

    public var wallThickness: Double {
        get { wallType == .exterior ? exteriorThickness : interiorThickness }
        set { if wallType == .exterior { exteriorThickness = newValue } else { interiorThickness = newValue } }
    }
    public var doorWidth: Double = 900
    public var doorHeight: Double = 2100
    public var windowWidth: Double = 1200
    public var windowHeight: Double = 1200
    public var windowSill: Double = 900
    public init() {}
}

@MainActor
public protocol Tool: AnyObject {
    var id: ToolID { get }
    func activate(_ env: ToolEnvironment)
    func deactivate(_ env: ToolEnvironment)
    func handle(_ event: ToolEvent, _ env: ToolEnvironment)
}

/// Everything a tool needs: the document, selection, editing context, camera for
/// screen-space tolerances, and the overlay it draws into. Observable so the UI
/// follows selection, status and overlay changes.
@MainActor
@Observable
public final class ToolEnvironment {
    public let document: Document
    public var selection: Set<SelectionItem> = []
    public var hover: SelectionItem?
    /// Entity whose loose geometry is being edited. The root by default.
    public var context: EntityID
    public var camera = Camera()
    public var viewportSize = Vec2(1000, 700)
    public var overlay = RenderOverlay()
    public var status: String = ""
    /// Text shown in the value control box (what a typed value would mean right now).
    public var valueHint: String = ""
    public var pixelTolerance: Double = 8
    public var style = RenderStyle()
    public var defaults = BuildingDefaults()
    /// Selected storey: new walls start at its elevation and the ground plane is its floor.
    public var activeLevelID: UUID?
    /// Interior view: geometry above this world height is hidden (dollhouse cut).
    public var interiorView = true
    /// Room name and area labels over the viewport.
    public var showRoomLabels = true
    /// Viewport: material textures, window glass and door leaves.
    public var showTextures = true
    public var showGlass = true
    public var showDoors = true
    /// Ventilation ducts, valves and grilles coloured by system.
    public var showSystemColors = true

    /// The physical piece (a slat, a tread) clicked on when an object was selected: the
    /// object and the index of the part in its mesh.
    public var selectedPart: (entity: EntityID, index: Int)?

    /// The selected part's record, when one is selected and still exists.
    public var selectedPartInfo: MeshPart? {
        guard let sp = selectedPart, selection.contains(.entity(sp.entity)), let mesh = document.model[sp.entity]?.localMesh(),
              mesh.parts.indices.contains(sp.index) else { return nil }
        return mesh.parts[sp.index]
    }

    /// The photorealistic render window is open.
    public var showPhotoRender = false

    /// The tag furniture, soft furnishings and portable lamps go on.
    public static let furnishingTagName = "Møblering"
    /// Whether the furnishing tag is shown (true when the model has none).
    public var showFurnishing: Bool {
        document.model.settings.tags.first { $0.name == Self.furnishingTagName }?.visible ?? true
    }
    /// Shows or hides all furnishing at once (an undoable change to the tag).
    public func setFurnishing(_ visible: Bool) {
        guard let tag = document.model.settings.tags.first(where: { $0.name == Self.furnishingTagName }), tag.visible != visible else { return }
        document.perform(visible ? "Vis møblering" : "Skjul møblering") { tx in
            tx.modifySettings { s in if let i = s.tags.firstIndex(where: { $0.id == tag.id }) { s.tags[i].visible = visible } }
        }
    }
    /// Direction of the last edge the cursor passed over: the reference for parallel and
    /// perpendicular inference.
    public var referenceDirection: Vec3?
    /// True while a tool holds the mouse (a gizmo handle): drags go to the tool, not the camera.
    public var toolCapturesDrag = false
    /// Section plane: geometry on the normal's side of the plane through `point` is cut away.
    public var sectionPlane: SectionPlane?
    /// Rule failures as badges pinned in the viewport.
    public var showBadges = true
    /// Result the user picked in the problems list; the viewport highlights its badge.
    public var focusedResultID: String?
    public var interiorCutHeight: Double = 2000
    /// Camera the viewport should adopt (set when restoring a saved scene).
    public var pendingCamera: Camera?

    public private(set) var activeToolID: ToolID = .select
    @ObservationIgnored public private(set) var activeTool: Tool

    public init(document: Document) {
        self.document = document
        self.context = document.model.rootID
        self.activeTool = SelectTool()
        activeTool.activate(self)
    }

    public func setTool(_ id: ToolID) {
        guard id != activeToolID else { return }
        activeTool.deactivate(self)
        clearOverlay()
        activeToolID = id
        activeTool = id.makeTool()
        activeTool.activate(self)
    }

    public func handle(_ event: ToolEvent) {
        activeTool.handle(event, self)
    }

    /// Turns the selected entities into instances of one new component each (copies made
    /// afterwards share it), or with `makeUnique`, detaches them from their component.
    public func setComponent(makeUnique: Bool = false) {
        let ids = selection.entities
        guard !ids.isEmpty else { return }
        let model = self.model
        document.perform(makeUnique ? "Gjør unik" : "Lag komponent") { tx in
            for id in ids {
                guard var links = model[id]?.links else { continue }
                links.componentID = makeUnique ? nil : UUID()
                tx.setLinks(id, links)
            }
        }
    }

    /// Duplicates the selected entities in place (offset by nothing; use Move to place).
    @discardableResult
    public func duplicateSelection(offset: Vec3 = .zero) -> Set<SelectionItem> {
        var copies: Set<SelectionItem> = []
        let ids = selection.entities
        guard !ids.isEmpty else { return [] }
        let model = self.model
        document.perform("Duplicate") { tx in
            for id in ids {
                guard let e = model[id] else { continue }
                let copy = Entity(name: e.name, transform: Transform.translation(offset) * e.transform, content: e.content, geometry: e.geometry)
                var c = copy
                c.color = e.color
                c.materials = e.materials
                c.tag = e.tag
                c.links = EntityLinks(componentID: e.links.componentID, host: e.links.host)   // copies stay instances of the component
                tx.insert(c, parent: e.parent ?? model.rootID)
                copies.insert(.entity(c.id))
                // Children of groups are copied one level deep.
                for child in model.children(of: id) {
                    var cc = Entity(name: child.name, transform: child.transform, content: child.content, geometry: child.geometry)
                    cc.color = child.color
                    cc.materials = child.materials
                    cc.links = EntityLinks(componentID: child.links.componentID)
                    tx.insert(cc, parent: c.id)
                }
            }
        }
        selection = copies
        return copies
    }

    /// Guide lines, drawn faintly in every overlay.
    func addGuides(_ o: inout RenderOverlay) {
        for g in model.settings.guides {
            o.lines.append(RenderOverlay.Line(g.point - g.direction * 1e5, g.point + g.direction * 1e5, color: SIMD4(0.55, 0.35, 0.85, 0.45), width: 1, depthTested: true))
        }
    }

    public func clearOverlay() {
        var o = RenderOverlay()
        addGuides(&o)
        o.version = overlay.version + 1
        overlay = o
        status = ""
        valueHint = ""
    }

    public func setOverlay(_ body: (inout RenderOverlay) -> Void) {
        var o = RenderOverlay()
        addGuides(&o)
        o.version = overlay.version + 1
        body(&o)
        overlay = o
    }

    // MARK: - Levels

    public var activeLevel: Level {
        let levels = model.settings.sortedLevels
        if let id = activeLevelID, let l = levels.first(where: { $0.id == id }) { return l }
        return levels.first ?? Level(name: "1. etasje", elevation: 0)
    }

    /// Height from the active level's floor to the next level's floor (or its own height).
    public var activeLevelRise: Double {
        let levels = model.settings.sortedLevels
        let current = activeLevel
        if let next = levels.first(where: { $0.elevation > current.elevation + 1 }) { return next.elevation - current.elevation }
        return current.height
    }

    /// Plane new geometry lands on when nothing else is hit.
    public var groundPlane: Plane { Plane(origin: Vec3(0, 0, activeLevel.elevation), normal: .unitZ) }

    /// World height above which geometry is hidden in interior view, nil otherwise.
    public var clipZ: Double? { interiorView ? activeLevel.elevation + interiorCutHeight : nil }

    // MARK: - Geometry helpers

    public var model: Model { document.model }

    public var contextTransform: Transform { model.worldTransform(of: context) }

    public func toLocal(_ worldPoint: Vec3) -> Vec3 { contextTransform.inverse.apply(toPoint: worldPoint) }
    public func toLocal(vector v: Vec3) -> Vec3 { contextTransform.inverse.apply(toVector: v) }
    public func toWorld(_ localPoint: Vec3) -> Vec3 { contextTransform.apply(toPoint: localPoint) }

    public func project(_ p: Vec3) -> Vec2? { camera.project(p, viewportSize: viewportSize) }

    /// World units covered by one screen point at the depth of `p`.
    public func worldPerPixel(at p: Vec3) -> Double {
        if camera.isPerspective {
            let depth = max(1, (p - camera.position).dot(camera.forward))
            return 2 * depth * tan(camera.fovY / 2) / max(1, viewportSize.y)
        }
        return camera.visibleHeight / max(1, viewportSize.y)
    }

    /// Enters a group for editing, or leaves the current one when `entity` is nil.
    public func enterContext(_ entity: EntityID?) {
        if let entity, model[entity] != nil {
            context = entity
        } else if let parent = model[context]?.parent {
            context = parent
        }
        selection.removeAll()
        hover = nil
        clearOverlay()
    }

    // MARK: - Overlay helpers used by tools

    func snapColor(_ snap: Snap) -> SIMD4<Float> {
        switch snap.kind {
        case .endpoint: SIMD4(0.2, 0.75, 0.2, 1)
        case .intersection: SIMD4(0.1, 0.1, 0.1, 1)
        case .onGuide: SIMD4(0.55, 0.35, 0.85, 1)
        case .parallel, .perpendicular: SIMD4(0.85, 0.2, 0.75, 1)
        case .midpoint: SIMD4(0.1, 0.65, 0.85, 1)
        case .onEdge: SIMD4(0.85, 0.2, 0.2, 1)
        case .onFace, .onEntity: SIMD4(0.2, 0.3, 0.9, 1)
        case .axis(.x): style.axisX
        case .axis(.y): style.axisY
        case .axis(.z): style.axisZ
        case .onPlane, .ground, .free: SIMD4(0.3, 0.3, 0.3, 0.6)
        }
    }

    func drawSnap(_ snap: Snap, into o: inout RenderOverlay) {
        let c = snapColor(snap)
        if let dir = snap.direction, let a = snap.anchor {
            o.lines.append(RenderOverlay.Line(a - dir * 1e5, a + dir * 1e5, color: SIMD4(c.x, c.y, c.z, 0.5), width: 1))
        }
        if case .axis(let axis) = snap.kind, let a = snap.anchor {
            let far = 1e5
            o.lines.append(RenderOverlay.Line(a - axis.direction * far, a + axis.direction * far, color: SIMD4(c.x, c.y, c.z, 0.5), width: 1))
        }
        if snap.kind != .free, snap.kind != .ground, snap.kind != .onPlane {
            o.points.append(RenderOverlay.Point(snap.point, color: c, size: 9))
        }
    }
}

/// A section through the model: everything on the normal's side of the plane is hidden.
public struct SectionPlane: Sendable, Equatable {
    public var point: Vec3
    public var normal: Vec3
    public init(point: Vec3, normal: Vec3) {
        self.point = point
        self.normal = normal.normalized
    }
}
