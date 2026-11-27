import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadTools
import SwiftUI

/// Parameters of a selected wall: thickness, height, justification and its openings.
struct WallProperties: View {
    let env: ToolEnvironment
    let entity: Entity
    let spec: WallSpec

    var body: some View {
        Form {
            TextField("Name", text: Binding(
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
                    Text("Press D or V and click the wall to add a door or window.")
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

/// Rooms detected from the walls, with areas.
struct RoomsPane: View {
    let rooms: [DetectedRoom]

    var body: some View {
        if !rooms.isEmpty {
            Form {
                Section("Rom (\(rooms.count))") {
                    ForEach(rooms) { room in
                        LabeledContent("Rom \(room.id + 1)", value: String(format: "%.2f m²", room.areaSquareMetres))
                    }
                    LabeledContent("Netto gulvareal", value: String(format: "%.2f m²", rooms.reduce(0) { $0 + $1.areaSquareMetres }))
                        .fontWeight(.semibold)
                }
            }
            .formStyle(.grouped)
        }
    }
}

/// Text labels projected over the viewport: room names and areas.
struct RoomLabelsOverlay: View {
    let env: ToolEnvironment
    let rooms: [DetectedRoom]

    var body: some View {
        GeometryReader { geo in
            ForEach(rooms) { room in
                if let p = env.project(Vec3(room.labelPoint.x, room.labelPoint.y, 0)) {
                    VStack(spacing: 1) {
                        Text("Rom \(room.id + 1)").font(.caption.weight(.semibold))
                        Text(String(format: "%.2f m²", room.areaSquareMetres)).font(.caption2)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                    .position(x: p.x, y: geo.size.height - p.y)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
