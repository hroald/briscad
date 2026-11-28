import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadRules
import BriscadTools
import SwiftUI

/// Parameters of a selected wall: thickness, height, justification and its openings.
struct WallProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let spec: WallSpec

    var body: some View {
        Form {
            TextField("Navn", text: Binding(
                get: { entity.name },
                set: { new in env.document.perform("Rename") { tx in tx.setName(entity.id, new) } }
            ))
            Section("Vegg") {
                LengthField("Tykkelse", value: spec.thickness) { v in update("Wall thickness") { $0.thickness = max(10, v) } }
                LengthField("Høyde", value: spec.height) { v in update("Wall height") { $0.height = max(10, v) } }
                Picker("Justering", selection: Binding(
                    get: { spec.justification },
                    set: { j in update("Wall justification") { $0.justification = j } }
                )) {
                    ForEach(WallSpec.Justification.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent("Lengde", value: LengthFormatter.string(spec.totalLength))
                LabeledContent("Segmenter", value: "\(spec.segmentCount)")
                Toggle("Lukket", isOn: Binding(
                    get: { spec.closed },
                    set: { c in update("Wall closed") { $0.closed = c && spec.points.count >= 3 } }
                ))
            }
            Section("Åpninger (\(spec.openings.count))") {
                ForEach(spec.openings) { o in
                    OpeningRow(opening: o, segmentLength: spec.segmentLength(o.segment)) { new in
                        update("Opening") { s in
                            if let i = s.openings.firstIndex(where: { $0.id == o.id }) { s.openings[i] = new }
                        }
                    } onDelete: {
                        update("Delete opening") { s in s.openings.removeAll { $0.id == o.id } }
                    }
                }
                if spec.openings.isEmpty {
                    Text("Trykk D eller V og klikk veggen for å legge til dør eller vindu.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func update(_ name: String, _ body: (inout WallSpec) -> Void) {
        var s = spec
        body(&s)
        env.document.perform(name) { tx in tx.setContent(entity.id, .parametric(.wall(s))) }
    }
}

private struct OpeningRow: View {
    let opening: WallOpening
    let segmentLength: Double
    let onChange: (WallOpening) -> Void
    let onDelete: () -> Void

    var body: some View {
        DisclosureGroup {
            Picker("Type", selection: Binding(get: { opening.kind }, set: { k in var o = opening; o.kind = k; if k == .door { o.sill = 0 }; onChange(o) })) {
                ForEach(WallOpening.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            LengthField("Bredde", value: opening.width) { v in var o = opening; o.width = max(50, v); onChange(o) }
            LengthField("Høyde", value: opening.height) { v in var o = opening; o.height = max(50, v); onChange(o) }
            LengthField("Brystning", value: opening.sill) { v in var o = opening; o.sill = max(0, v); onChange(o) }
            ShapePicker(shape: opening.shape, width: opening.width, height: opening.height) { s in var o = opening; o.shape = s; onChange(o) }
            ListField("Sprosser (fra start)", values: opening.mullions) { v in var o = opening; o.mullions = v; onChange(o) }
            ListField("Tverrposter (fra brystning)", values: opening.transoms) { v in var o = opening; o.transoms = v; onChange(o) }
            if opening.kind == .door {
                Picker("Hengsel", selection: Binding(get: { opening.hinge }, set: { h in var o = opening; o.hinge = h; onChange(o) })) {
                    ForEach(WallOpening.Hinge.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Slår mot venstre side", isOn: Binding(get: { opening.opensToLeft }, set: { v in var o = opening; o.opensToLeft = v; onChange(o) }))
                Picker("Dørblad", selection: Binding(get: { Int(opening.openAngle.rounded()) }, set: { v in var o = opening; o.openAngle = Double(v); onChange(o) })) {
                    Text("Lukket").tag(0); Text("Litt åpen").tag(30); Text("Halvåpen").tag(60); Text("Åpen").tag(90)
                }
                Toggle("Glassdør", isOn: Binding(get: { opening.glazed }, set: { v in var o = opening; o.glazed = v; onChange(o) }))
            }
            LengthField("Avstand fra start", value: opening.offset) { v in
                var o = opening; o.offset = min(max(0, v), max(0, segmentLength - o.width)); onChange(o)
            }
            Button("Slett", role: .destructive, action: onDelete)
        } label: {
            HStack {
                Image(systemName: opening.kind == .window ? "window.horizontal" : "door.left.hand.open")
                Text("\(opening.kind.title) \(Int(opening.width))×\(Int(opening.height))")
                Spacer()
                Text("seg \(opening.segment + 1)").foregroundStyle(.secondary).font(.caption)
            }
        }
    }
}

/// Rooms detected from the walls, grouped by level, with editable name and usage.
struct RoomsPane: View {
    let env: ToolEnvironment
    let rooms: [DetectedRoom]
    let results: [RuleResult]

    var body: some View {
        let levels = env.model.settings.sortedLevels
        Form {
            if rooms.isEmpty {
                Text("Tegn lukkede vegger for å få rom.").foregroundStyle(.secondary)
            }
            ForEach(levels) { level in
                let mine = rooms.filter { abs($0.z - level.elevation) <= 50 }
                if !mine.isEmpty {
                    Section("\(level.name) · \(mine.count) rom · \(String(format: "%.2f m²", mine.reduce(0) { $0 + $1.areaSquareMetres }))") {
                        ForEach(mine) { room in
                            RoomRow(env: env, room: room, failCount: results.filter { $0.subjectID == "room-\(room.id)" && $0.status == .fail }.count)
                        }
                    }
                }
            }
            if !rooms.isEmpty {
                LabeledContent("Netto gulvareal totalt", value: String(format: "%.2f m²", rooms.reduce(0) { $0 + $1.areaSquareMetres }))
                    .fontWeight(.semibold)
            }
        }
        .formStyle(.grouped)
    }
}

private struct RoomRow: View {
    let env: ToolEnvironment
    let room: DetectedRoom
    let failCount: Int

    private var annotation: RoomAnnotation? { env.model.settings.annotation(for: room.polygon, z: room.z) }

    var body: some View {
        DisclosureGroup {
            TextField("Navn", text: Binding(get: { annotation?.name ?? "" }, set: { v in update { $0.name = v } }), prompt: Text("Rom \(room.id + 1)"))
            Picker("Bruk", selection: Binding(get: { annotation?.usage ?? .oppholdsrom }, set: { u in update { $0.usage = u } })) {
                ForEach(RoomUsage.allCases) { Text($0.title).tag($0) }
            }
            if annotation?.usage == .soverom {
                Stepper("Senger: \(annotation?.beds ?? 1)", value: Binding(get: { annotation?.beds ?? 1 }, set: { v in update { $0.beds = max(1, v) } }), in: 1...6)
            }
            LabeledContent("Omkrets", value: String(format: "%.2f m", room.perimeter / 1000))
            LabeledContent("Gulvbelegg") {
                MaterialMenu(selection: finish?.materialID(slot: 0), custom: env.model.settings.customMaterials) { id in setFinish(id) }
            }
            LabeledContent("Veggkledning") {
                MaterialMenu(selection: wallFinish?.materialID(slot: 0), custom: env.model.settings.customMaterials) { id in setWallFinish(id, height: wallFinish?.content.wallFinish?.height) }
            }
            if let wf = wallFinish?.content.wallFinish {
                LengthField("Kledning opp til", value: wf.height) { v in setWallFinish(wallFinish?.materialID(slot: 0), height: max(100, v)) }
                LabeledContent("Kledning", value: String(format: "%.1f m²", wf.area))
            }
        } label: {
            HStack {
                Text(annotation?.name ?? "Rom \(room.id + 1)")
                if let a = annotation { Text(a.usage.title).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if failCount > 0 {
                    Text("\(failCount)").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(.red)).foregroundStyle(.white)
                }
                Text(String(format: "%.2f m²", room.areaSquareMetres)).monospacedDigit()
            }
        }
    }

    /// This room's floor finish layer, if it has one.
    private var finish: Entity? {
        env.model.allEntities.first { e in
            guard let s = e.content.slab, s.construction == .finish, abs(s.topZ - FloorFinish.thickness - room.z) < 1 else { return false }
            return room.polygon.contains(s.polygon.outer.reduce(Vec2.zero, +) / Double(max(1, s.polygon.outer.count))) || s.outline == room.polygon.outer
        }
    }

    /// This room's wall finish, if it has one.
    private var wallFinish: Entity? {
        env.model.allEntities.first { e in
            guard let w = e.content.wallFinish, abs(w.baseZ - room.z) < 1, w.outline.count >= 3 else { return false }
            let c = w.outline.reduce(Vec2.zero, +) / Double(w.outline.count)
            return room.polygon.contains(c)
        }
    }

    private func setWallFinish(_ id: String?, height: Double?) {
        let old = wallFinish?.id
        let point = room.labelPoint, z = room.z
        let material = id.flatMap { env.model.settings.material($0) }
        env.document.perform("Veggkledning") { tx in
            if let old { tx.remove(old) }
            if let material { WallFinish.apply(material, at: point, z: z, height: height, into: &tx) }
        }
    }

    private func setFinish(_ id: String?) {
        let old = finish?.id
        let point = room.labelPoint, z = room.z
        let material = id.flatMap { env.model.settings.material($0) }
        env.document.perform("Gulvbelegg") { tx in
            if let old { tx.remove(old) }
            if let material { FloorFinish.apply(material, at: point, z: z, into: &tx) }
        }
    }

    private func update(_ body: @escaping (inout RoomAnnotation) -> Void) {
        let anchor = room.labelPoint, z = room.z, id = room.id
        env.document.perform("Room") { tx in
            tx.modifySettings { s in
                if let i = s.rooms.firstIndex(where: { abs($0.z - z) < 1 && room.polygon.contains($0.anchor) }) {
                    body(&s.rooms[i])
                } else {
                    var a = RoomAnnotation(anchor: anchor, z: z, name: "Rom \(id + 1)")
                    body(&a)
                    s.rooms.append(a)
                }
            }
        }
    }
}

/// Text labels projected over the viewport: room names, areas, problem badges and dimensions.
struct RoomLabelsOverlay: View {
    let env: ToolEnvironment
    let rooms: [DetectedRoom]
    let results: [RuleResult]

    var body: some View {
        GeometryReader { geo in
            ForEach(env.model.allEntities.filter { $0.content.sketch != nil }) { e in
                if let sk = e.content.sketch {
                    let t = env.model.worldTransform(of: e.id)
                    ForEach(sk.lines) { line in
                        let a = sk.position(line.a), b = sk.position(line.b)
                        let mid = t.apply(toPoint: Vec3((a.x + b.x) / 2, (a.y + b.y) / 2, sk.baseZ))
                        let locked = sk.constraints.contains { if case .length(let l, _) = $0 { return l == line.id } else { return false } }
                        if env.clipZ.map({ mid.z < $0 }) ?? true, let p = env.project(mid) {
                            Text((locked ? "🔒 " : "") + LengthFormatter.string(a.distance(to: b)))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.blue)
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 3))
                                .position(x: p.x, y: geo.size.height - p.y - 10)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
            ForEach(env.model.allEntities.filter { $0.content.text != nil }) { e in
                if let t = e.content.text {
                    let p3 = env.model.worldTransform(of: e.id).apply(toPoint: t.position)
                    if env.clipZ.map({ p3.z < $0 }) ?? true, let p = env.project(p3) {
                        Text(t.text)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 4))
                            .position(x: p.x, y: geo.size.height - p.y)
                            .allowsHitTesting(false)
                    }
                }
            }
            ForEach(env.model.allEntities.filter { $0.content.dimension != nil }) { e in
                if let dim = e.content.dimension {
                    let t = env.model.worldTransform(of: e.id)
                    let mid = t.apply(toPoint: dim.midpoint)
                    if env.clipZ.map({ mid.z < $0 }) ?? true, let p = env.project(mid) {
                        Text(LengthFormatter.string(dim.length))
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 3))
                            .position(x: p.x, y: geo.size.height - p.y - 8)
                            .allowsHitTesting(false)
                    }
                }
            }
            // Interior view: only the active level's rooms; exterior: everything.
            let visible = env.showRoomLabels ? (env.interiorView ? rooms.filter { abs($0.z - env.activeLevel.elevation) <= 50 } : rooms) : []
            ForEach(visible) { room in
                if let p = env.project(Vec3(room.labelPoint.x, room.labelPoint.y, room.z)) {
                    let fails = results.filter { $0.subjectID == "room-\(room.id)" && $0.status == .fail }.count
                    let name = env.model.settings.annotation(for: room.polygon, z: room.z)?.name ?? "Rom \(room.id + 1)"
                    VStack(spacing: 1) {
                        HStack(spacing: 4) {
                            Text(name).font(.caption.weight(.semibold))
                            if fails > 0 { Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(.red) }
                        }
                        Text(String(format: "%.2f m²", room.areaSquareMetres)).font(.caption2)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                    .position(x: p.x, y: geo.size.height - p.y)
                    .allowsHitTesting(false)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Rule badges over the viewport. Each badge is offset from the top-left corner rather than
/// positioned in a full-size container, so the layer only covers the badges themselves and
/// scrolling, zooming and clicks elsewhere still reach the 3D view.
struct RuleBadgeLayer: View {
    let env: ToolEnvironment
    let results: [RuleResult]

    var body: some View {
        if env.showBadges {
            let fails = Dictionary(grouping: results.filter { $0.status == .fail && $0.anchor != nil && !$0.subjectID.hasPrefix("room-") }, by: \.subjectID)
            let height = env.viewportSize.y
            ZStack(alignment: .topLeading) {
                ForEach(Array(fails.keys.sorted()), id: \.self) { key in
                    if let list = fails[key], let anchor = list.first?.anchor,
                       env.clipZ.map({ anchor.z - 1500 < $0 }) ?? true, let p = env.project(anchor) {
                        // Offset (not position): the layout frame stays a badge-sized box in the corner.
                        RuleBadge(env: env, results: list)
                            .fixedSize()
                            .frame(width: 44, height: 20)
                            .offset(x: p.x - 22, y: height - p.y - 10)
                    }
                }
            }
        }
    }
}

/// A badge for one object's rule failures: colour by the worst severity, a count, and a
/// popover with every finding when clicked.
struct RuleBadge: View {
    let env: ToolEnvironment
    let results: [RuleResult]
    @State private var open = false

    var body: some View {
        let worst = results.map(\.rule.severity).max() ?? .anbefaling
        let focused = results.contains { $0.id == env.focusedResultID }
        Button { open.toggle(); env.focusedResultID = results.first?.id } label: {
            HStack(spacing: 3) {
                Image(systemName: worst == .anbefaling ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                if results.count > 1 { Text("\(results.count)") }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(worst == .anbefaling ? Color.yellow.opacity(0.9) : (worst == .krav ? Color.red : Color.orange), in: Capsule())
            .scaleEffect(focused ? 1.3 : 1)
        }
        .buttonStyle(.plain)
        .help(results.map(\.rule.title).joined(separator: "\n"))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(results.first?.subjectName ?? "").font(.headline)
                ForEach(results) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(r.rule.severity.title)
                                .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(r.rule.severity == .anbefaling ? Color.blue : (r.rule.severity == .krav ? Color.red : Color.orange), in: Capsule())
                            Text(r.rule.title).font(.callout.weight(.medium))
                        }
                        Text(r.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Text(r.rule.source).font(.caption).foregroundStyle(.secondary)
                            if let ref = r.rule.reference, let url = URL(string: ref) { Link("DiBK", destination: url).font(.caption) }
                        }
                    }
                }
            }
            .padding(14)
            .frame(width: 360)
        }
    }
}


/// Shape of an opening with its parameters.
struct ShapePicker: View {
    let shape: OpeningShape
    let width: Double
    let height: Double
    let onChange: (OpeningShape) -> Void

    private var kind: String {
        switch shape {
        case .rectangle: "rectangle"
        case .trapezoid: "trapezoid"
        case .triangle: "triangle"
        case .circle: "circle"
        case .arch: "arch"
        case .gable: "gable"
        }
    }

    var body: some View {
        Picker("Form", selection: Binding(get: { kind }, set: { k in onChange(defaultShape(k)) })) {
            Text("Rektangel").tag("rectangle")
            Text("Trapes (skrå topp)").tag("trapezoid")
            Text("Trekant").tag("triangle")
            Text("Rund").tag("circle")
            Text("Bue").tag("arch")
            Text("Gavl (møne)").tag("gable")
        }
        switch shape {
        case .trapezoid(let l, let r):
            LengthField("Høyde venstre", value: l) { v in onChange(.trapezoid(leftHeight: v, rightHeight: r)) }
            LengthField("Høyde høyre", value: r) { v in onChange(.trapezoid(leftHeight: l, rightHeight: v)) }
        case .triangle(let apex):
            LengthField("Topp fra venstre", value: apex * width) { v in onChange(.triangle(apex: max(0, min(1, v / width)))) }
        case .gable(let l, let r, let peak):
            LengthField("Høyde venstre", value: l) { v in onChange(.gable(leftHeight: v, rightHeight: r, peak: peak)) }
            LengthField("Høyde høyre", value: r) { v in onChange(.gable(leftHeight: l, rightHeight: v, peak: peak)) }
            LengthField("Møne fra venstre", value: peak * width) { v in onChange(.gable(leftHeight: l, rightHeight: r, peak: max(0, min(1, v / width)))) }
        default:
            EmptyView()
        }
    }

    private func defaultShape(_ k: String) -> OpeningShape {
        switch k {
        case "trapezoid": .trapezoid(leftHeight: height, rightHeight: height * 0.6)
        case "triangle": .triangle(apex: 0.5)
        case "circle": .circle
        case "arch": .arch
        case "gable": .gable(leftHeight: height * 0.6, rightHeight: height * 0.6, peak: 0.5)
        default: .rectangle
        }
    }
}


/// Comma-separated millimetre positions, e.g. "1250" or "600, 1200".
struct ListField: View {
    let label: String
    let values: [Double]
    let onCommit: ([Double]) -> Void
    @State private var text = ""

    init(_ label: String, values: [Double], onCommit: @escaping ([Double]) -> Void) {
        self.label = label
        self.values = values
        self.onCommit = onCommit
    }

    var body: some View {
        TextField(label, text: $text, prompt: Text("ingen"))
            .onAppear { text = values.map { String(Int($0.rounded())) }.joined(separator: ", ") }
            .onChange(of: values) { _, new in text = new.map { String(Int($0.rounded())) }.joined(separator: ", ") }
            .onSubmit {
                let parsed = text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }).compactMap { LengthFormatter.parse(String($0)) }
                onCommit(parsed.sorted())
            }
    }
}
