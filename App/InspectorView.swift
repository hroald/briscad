import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadQuantities
import BriscadRules
import BriscadTools
import SwiftUI

struct InspectorView: View {
    let env: ToolEnvironment
    @Bindable var editor: EditorState
    let rooms: [DetectedRoom]
    let results: [RuleResult]

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $editor.inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    if tab == .compliance, results.contains(where: { $0.status == .fail }) {
                        Text("\(tab.title) ⚠︎").tag(tab)
                    } else {
                        Text(tab.title).tag(tab)
                    }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(8)
            Divider()
            switch editor.inspectorTab {
            case .objects:
                ContextBar(env: env)
                Divider()
                OutlineList(env: env)
                Divider()
                PropertiesPane(env: env)
                    .frame(maxHeight: 400)
            case .rooms:
                RoomsPane(env: env, rooms: rooms, results: results)
            case .layers:
                TagsAndTexturesSection(env: env)
            case .compliance:
                CompliancePane(env: env, results: results)
            case .quantities:
                QuantitiesPane(env: env)
            }
        }
    }
}

private struct ContextBar: View {
    let env: ToolEnvironment
    var body: some View {
        HStack {
            let name = env.model[env.context]?.name ?? "Model"
            Image(systemName: env.context == env.model.rootID ? "house" : "folder.badge.gearshape")
                .foregroundStyle(.secondary)
            Text(env.context == env.model.rootID ? "Modell" : "Redigerer \(name)")
                .font(.callout)
            Spacer()
            if env.context != env.model.rootID {
                Button("Lukk") { env.enterContext(nil) }
                    .controlSize(.small)
            }
        }
        .padding(8)
    }
}

private struct OutlineList: View {
    let env: ToolEnvironment

    private struct Row: Identifiable {
        let entity: Entity
        let depth: Int
        var id: EntityID { entity.id }
    }

    private struct LevelGroup: Identifiable {
        let id: String
        let title: String
        let rows: [Row]
    }

    /// Top-level objects grouped by the floor their base sits on, children nested below
    /// them; within a floor walls come first, then floors, stairs, cabinets, the rest.
    private var groups: [LevelGroup] {
        let levels = env.model.settings.sortedLevels
        func kindOrder(_ e: Entity) -> Int {
            if e.content.wall != nil { return 0 }
            if e.content.slab != nil { return 1 }
            if e.content.roof != nil { return 2 }
            if e.content.stair != nil { return 3 }
            if e.content.cabinet != nil || e.content.isGroup { return 4 }
            if e.content.sketch != nil || e.content.dimension != nil || e.content.image != nil { return 6 }
            return 5
        }
        /// The floor an object belongs to: its base (walls, stairs, roof), a floor slab's top,
        /// or where it is placed, with some tolerance for things just below a floor.
        func floorZ(_ e: Entity) -> Double {
            let t = env.model.worldTransform(of: e.id)
            if let w = e.content.wall { return t.apply(toPoint: Vec3(0, 0, w.baseZ)).z }
            if let s = e.content.slab { return t.apply(toPoint: Vec3(0, 0, s.topZ)).z }
            if let st = e.content.stair { return t.apply(toPoint: Vec3(0, 0, st.baseZ)).z }
            if let r = e.content.roof { return t.apply(toPoint: Vec3(0, 0, r.baseZ)).z }
            if let sk = e.content.sketch { return t.apply(toPoint: Vec3(0, 0, sk.baseZ)).z }
            if let r = e.content.railing { return t.apply(toPoint: Vec3(0, 0, r.baseZ)).z }
            if let k = e.content.skirting { return t.apply(toPoint: Vec3(0, 0, k.baseZ)).z }
            let b = env.model.worldBounds(of: e.id)
            return b.isEmpty ? t.translation.z : max(b.min.z, t.translation.z)
        }
        var byLevel: [UUID?: [Entity]] = [:]
        for e in env.model.children(of: env.model.rootID) {
            let z = floorZ(e)
            let level = levels.last { $0.elevation <= z + 300 }
            byLevel[level?.id, default: []].append(e)
        }
        func rows(for entities: [Entity]) -> [Row] {
            var out: [Row] = []
            func visit(_ e: Entity, depth: Int) {
                out.append(Row(entity: e, depth: depth))
                for c in env.model.children(of: e.id) { visit(c, depth: depth + 1) }
            }
            for e in entities.sorted(by: { (kindOrder($0), $0.name) < (kindOrder($1), $1.name) }) { visit(e, depth: 0) }
            return out
        }
        var out: [LevelGroup] = []
        if let below = byLevel[nil], !below.isEmpty {
            out.append(LevelGroup(id: "below", title: "Under 1. etasje", rows: rows(for: below)))
        }
        for level in levels {
            guard let entities = byLevel[level.id], !entities.isEmpty else { continue }
            out.append(LevelGroup(id: level.id.uuidString, title: level.name, rows: rows(for: entities)))
        }
        if levels.isEmpty, let all = byLevel[nil] {
            return [LevelGroup(id: "all", title: "Objekter", rows: rows(for: all))]
        }
        return out
    }

    private var rows: [Row] { groups.flatMap(\.rows) }

    var body: some View {
        let binding = Binding<Set<EntityID>>(
            get: { env.selection.entities },
            set: { ids in env.selection = Set(ids.map { SelectionItem.entity($0) }) }
        )
        List(selection: binding) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.rows) { row in
                        HStack(spacing: 6) {
                            Image(systemName: row.entity.content.isGroup ? "folder" : (row.entity.content.wall != nil ? "rectangle.split.3x1" : (row.entity.content.stair != nil ? "stairs" : (row.entity.content.slab != nil ? "square.stack" : (row.entity.content.roof != nil ? "house" : (row.entity.content.cabinet != nil ? "cabinet" : (row.entity.content.dimension != nil ? "ruler" : (row.entity.content.image != nil ? "photo" : (row.entity.content.sketch != nil ? "pencil.and.ruler" : "cube")))))))))
                                .foregroundStyle(.secondary)
                            Text(row.entity.name)
                            if !row.entity.geometry.isEmpty {
                                Text("\(row.entity.geometry.faces.count) flater")
                                    .font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.leading, CGFloat(row.depth) * 14)
                        .tag(row.entity.id)
                    }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        Text("\(group.rows.filter { $0.depth == 0 }.count)").foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if rows.isEmpty && env.model.root.geometry.isEmpty {
                ContentUnavailableView("Tom modell", systemImage: "cube.transparent",
                                       description: Text("Trykk W og tegn vegger, eller R for et rektangel og P for å trekke det opp."))
            }
        }
    }
}

private struct PropertiesPane: View {
    let env: ToolEnvironment

    var body: some View {
        let document = env.document
        Group {
            if env.selection.count == 1, let item = env.selection.first {
                switch item {
                case .entity(let id):
                    if let e = document.model[id] {
                        VStack(spacing: 0) {
                            if let part = env.selectedPartInfo {
                                SelectedPartSection(part: part)
                            }
                            if let wall = e.content.wall {
                                WallProperties(env: env, entity: e, spec: wall)
                            } else if let stair = e.content.stair {
                                StairProperties(env: env, entity: e, spec: stair)
                            } else if let cabinet = e.content.cabinet {
                                CabinetProperties(env: env, entity: e, spec: cabinet)
                            } else if let sketch = e.content.sketch {
                                SketchProperties(env: env, entity: e, sketch: sketch)
                            } else if let railing = e.content.railing {
                                RailingProperties(env: env, entity: e, spec: railing)
                            } else if let skirting = e.content.skirting {
                                SkirtingProperties(env: env, entity: e, spec: skirting)
                            } else {
                                EntityProperties(document: document, entity: e)
                            }
                            if !e.content.materialSlotNames.isEmpty {
                                MaterialsSection(env: env, entity: e)
                            }
                            if let mesh = e.localMesh(), !mesh.parts.isEmpty {
                                CutListSection(entity: e, mesh: mesh)
                            }
                        }
                    }
                case .face(let id, let f):
                    if let g = document.model[id]?.geometry, g.faces[f] != nil {
                        Form {
                            LabeledContent("Flateareal", value: areaString(g.area(of: f)))
                            LabeledContent("Kanter", value: "\(g.edges(of: f).count)")
                            LabeledContent("Hull", value: "\(g.faces[f]!.holes.count)")
                            Button("Lag gruppe") { EditActions.makeGroup(env) }
                        }
                        .formStyle(.grouped)
                    }
                case .edge(let id, let e):
                    if let g = document.model[id]?.geometry, g.edges[e] != nil {
                        Form {
                            LabeledContent("Kantlengde", value: LengthFormatter.string(g.segment(e).length))
                            LabeledContent("Flater", value: "\(g.faces(using: e).count)")
                        }
                        .formStyle(.grouped)
                    }
                }
            } else if env.selection.count > 1 {
                VStack {
                    ContentUnavailableView("\(env.selection.count) valgt", systemImage: "cube.fill")
                    Button("Lag gruppe") { EditActions.makeGroup(env) }.padding(.bottom)
                }
            } else {
                ContentUnavailableView("Ingenting valgt", systemImage: "cursorarrow",
                                       description: Text("Klikk et objekt i modellen."))
            }
        }
    }

    private func areaString(_ mm2: Double) -> String {
        String(format: "%.3f m²", mm2 / 1_000_000)
    }
}

private struct EntityProperties: View {
    let document: BriscadModel.Document
    let entity: Entity

    var body: some View {
        let e = entity
        Form {
            TextField("Navn", text: Binding(
                get: { e.name },
                set: { new in document.perform("Rename") { tx in tx.setName(e.id, new) } }
            ))
            Section("Posisjon") {
                LengthField("X", value: e.transform.translation.x) { v in setPosition(axis: 0, v) }
                LengthField("Y", value: e.transform.translation.y) { v in setPosition(axis: 1, v) }
                LengthField("Z", value: e.transform.translation.z) { v in setPosition(axis: 2, v) }
            }
            if case .box(let size) = e.content {
                Section("Størrelse") {
                    LengthField("Bredde", value: size.x) { v in setSize(size, axis: 0, v) }
                    LengthField("Dybde", value: size.y) { v in setSize(size, axis: 1, v) }
                    LengthField("Høyde", value: size.z) { v in setSize(size, axis: 2, v) }
                }
            }
            if let img = e.content.image {
                Section("Underlag") {
                    LengthField("Bredde", value: img.width) { v in
                        var i = img; let f = v / img.width; i.width = v; i.height *= f
                        document.perform("Underlay size") { tx in tx.setContent(e.id, .image(i)) }
                    }
                    LengthField("Høyde", value: img.height) { v in
                        var i = img; let f = v / img.height; i.height = v; i.width *= f
                        document.perform("Underlay size") { tx in tx.setContent(e.id, .image(i)) }
                    }
                    Slider(value: Binding(get: { img.opacity }, set: { v in var i = img; i.opacity = v; document.perform("Underlay opacity") { tx in tx.setContent(e.id, .image(i)) } }), in: 0.1...1) {
                        Text("Gjennomsiktighet")
                    }
                    LabeledContent("Bilde", value: "\(img.pixelWidth) × \(img.pixelHeight) px")
                    Text("Bruk Kalibrer-verktøyet (C): klikk to punkter med kjent avstand og skriv inn avstanden.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            // Outer dimensions of any object, in its own frame (a rotated sofa still reads
            // width × depth × height).
            if let mesh = e.localMesh(), !mesh.isEmpty, e.content.dimension == nil {
                let b = mesh.bounds
                Section("Ytre mål") {
                    LabeledContent("Bredde", value: LengthFormatter.string(b.max.x - b.min.x))
                    LabeledContent("Dybde", value: LengthFormatter.string(b.max.y - b.min.y))
                    LabeledContent("Høyde", value: LengthFormatter.string(b.max.z - b.min.z))
                }
            }
            if let f = e.content.furniture {
                Section(f.kind.title) {
                    LengthField("Bredde", value: f.width) { v in var g = f; g.width = v; setParametric(.furniture(g)) }
                    LengthField("Dybde", value: f.depth) { v in var g = f; g.depth = v; setParametric(.furniture(g)) }
                    LengthField("Høyde", value: f.height) { v in var g = f; g.height = v; setParametric(.furniture(g)) }
                }
            }
            if let l = e.content.light {
                Section(l.title) {
                    LengthField(l.kind == .ledStrip ? "Profilbredde" : "Diameter", value: l.diameter) { v in var g = l; g.diameter = v; setParametric(.light(g)) }
                    if l.kind == .pendant || l.kind == .globe {
                        LengthField("Pendellengde (tak–underkant)", value: l.drop) { v in var g = l; g.drop = v; setParametric(.light(g)) }
                    }
                    if l.kind == .floorLamp || l.kind == .tableLamp {
                        LengthField("Høyde", value: l.drop) { v in var g = l; g.drop = v; setParametric(.light(g)) }
                    }
                    if l.kind == .ledStrip {
                        LengthField("Lengde", value: l.length) { v in var g = l; g.length = v; setParametric(.light(g)) }
                    }
                    TextField("Lysstrøm (lm)", value: Binding(get: { l.lumens }, set: { v in var g = l; g.lumens = max(0, v); setParametric(.light(g)) }), format: .number)
                    TextField("Fargetemperatur (K)", value: Binding(get: { l.kelvin }, set: { v in var g = l; g.kelvin = min(6500, max(1800, v)); setParametric(.light(g)) }), format: .number)
                }
            }
            if let p = e.content.fireplace {
                Section(p.title) {
                    LengthField("Diameter", value: p.diameter) { v in var g = p; g.diameter = v; setParametric(.fireplace(g)) }
                    LengthField("Høyde ovn", value: p.height) { v in var g = p; g.height = v; setParametric(.fireplace(g)) }
                    LengthField("Pipe, topp over gulv", value: p.flueTop) { v in var g = p; g.flueTop = v; setParametric(.fireplace(g)) }
                    LengthField("Gulvplate foran", value: p.hearthFront) { v in var g = p; g.hearthFront = v; setParametric(.fireplace(g)) }
                    LengthField("Gulvplate til sidene", value: p.hearthSide) { v in var g = p; g.hearthSide = v; setParametric(.fireplace(g)) }
                    LabeledContent("Røykrør / stålpipe", value: "Ø\(Int(p.flueDiameter)) / Ø\(Int(p.chimneyDiameter))")
                }
            }
            if let dim = e.content.dimension {
                Section("Mål") {
                    LabeledContent("Lengde", value: LengthFormatter.string(dim.length))
                    LengthField("Avstand fra målt linje", value: dim.offset.length) { v in
                        var d = dim
                        let dir = d.offset.isZeroLength ? Vec3.unitY : d.offset.normalized
                        d.offset = dir * v
                        document.perform("Dimension offset") { tx in tx.setContent(e.id, .parametric(.dimension(d))) }
                    }
                }
            }
            if !e.geometry.isEmpty {
                Section("Geometri") {
                    LabeledContent("Flater", value: "\(e.geometry.faces.count)")
                    LabeledContent("Kanter", value: "\(e.geometry.edges.count)")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setPosition(axis: Int, _ value: Double) {
        var t = entity.transform
        var p = t.translation
        p[axis] = value
        t.translation = p
        document.perform("Move") { tx in tx.setTransform(entity.id, t) }
    }

    private func setParametric(_ object: ParametricObject) {
        document.perform("Endre \(object.title.lowercased())") { tx in tx.setContent(entity.id, .parametric(object)) }
    }

    private func setSize(_ size: Vec3, axis: Int, _ value: Double) {
        guard value > 0 else { return }
        var s = size
        s[axis] = value
        document.perform("Resize") { tx in tx.setContent(entity.id, .box(size: s)) }
    }
}

/// Text field for a length in millimetres. Accepts `2400`, `2.4m`, `240 cm`.
struct LengthField: View {
    let label: String
    let value: Double
    let onCommit: (Double) -> Void
    @State private var text = ""

    init(_ label: String, value: Double, onCommit: @escaping (Double) -> Void) {
        self.label = label
        self.value = value
        self.onCommit = onCommit
    }

    var body: some View {
        TextField(label, text: $text)
            .onAppear { text = LengthFormatter.string(value) }
            .onChange(of: value) { _, new in text = LengthFormatter.string(new) }
            .onSubmit {
                if let v = LengthFormatter.parse(text) { onCommit(v) } else { text = LengthFormatter.string(value) }
            }
            .monospacedDigit()
    }
}


/// Material per part of the selected object.
struct MaterialsSection: View {
    let env: ToolEnvironment
    let entity: Entity

    var body: some View {
        Form {
            Section("Materialer") {
                ForEach(Array(entity.content.materialSlotNames.enumerated()), id: \.offset) { slot, name in
                    HStack {
                        Text(name)
                        Spacer()
                        MaterialMenu(selection: entity.materialID(slot: slot), custom: env.model.settings.customMaterials) { id in
                            env.document.perform("Material") { tx in tx.setMaterial(entity.id, slot: slot, id) }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxHeight: 260)
    }
}


/// The one piece clicked on (a slat, a tread): its name and cut size.
private struct SelectedPartSection: View {
    let part: MeshPart
    var body: some View {
        Form {
            Section("Valgt del: \(part.name)") {
                LabeledContent("Lengde", value: LengthFormatter.string(part.length))
                LabeledContent("Bredde", value: LengthFormatter.string(part.width))
                LabeledContent("Tykkelse", value: LengthFormatter.string(part.thickness))
                LabeledContent("Fas", value: part.chamfer > 0 ? "\(String(format: "%g", part.chamfer)) mm på langkanter" : "Ingen (rette kanter)")
                if !part.material.isEmpty { LabeledContent("Materiale", value: part.material) }
                if !part.note.isEmpty { Text(part.note).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The object's pieces as a cut list: identical pieces counted together.
private struct CutListSection: View {
    let entity: Entity
    let mesh: TriMesh
    var body: some View {
        let parts = MeshPartsCutList.parts(of: mesh, source: entity.name)
        Form {
            Section("Kappliste (\(mesh.parts.count) deler)") {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    LabeledContent {
                        Text("\(p.quantity) stk").monospacedDigit()
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(p.name)  \(Int(p.length)) × \(Int(p.width)) × \(Int(p.thickness))").monospacedDigit()
                            Text(p.notes.isEmpty ? p.material : "\(p.material), \(p.notes)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
