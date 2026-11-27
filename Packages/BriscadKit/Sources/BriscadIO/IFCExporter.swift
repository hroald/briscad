import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// IFC4 export (STEP physical file, Reference View style): project, site, building and one
/// storey per level; walls, slabs, roofs, stairs, railings, furniture and coverings as
/// triangulated face sets; doors and windows with their overall sizes; rooms as IfcSpace
/// with net floor area. Millimetres, Z up, world coordinates.
public enum IFCExporter {
    public static func write(_ model: Model, to url: URL, projectName: String? = nil) throws {
        try text(model, projectName: projectName ?? url.deletingPathExtension().lastPathComponent).data(using: .utf8)!.write(to: url)
    }

    /// IFC's 22-character base-64 GlobalId of a UUID.
    public static func globalID(_ uuid: UUID) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_$")
        let u = uuid.uuid
        let bytes = [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15]
        var out = String(chars[Int(bytes[0] >> 6)])
        // The remaining 126 bits as 21 six-bit digits.
        var bits: [UInt8] = []
        for (i, b) in bytes.enumerated() {
            for k in (0..<8).reversed() where !(i == 0 && k >= 6) { bits.append((b >> UInt8(k)) & 1) }
        }
        for j in 0..<21 {
            var v = 0
            for k in 0..<6 { v = v << 1 | Int(bits[j * 6 + k]) }
            out.append(chars[v])
        }
        return out
    }

    /// STEP string literal with ISO 10303-21 escapes for non-ASCII.
    static func str(_ s: String) -> String {
        var out = "'"
        for scalar in s.unicodeScalars {
            switch scalar {
            case "'": out += "''"
            case "\\": out += "\\\\"
            case _ where scalar.value < 128: out.unicodeScalars.append(scalar)
            default: out += String(format: "\\X2\\%04X\\X0\\", scalar.value)
            }
        }
        return out + "'"
    }

    static func num(_ v: Double) -> String {
        let s = String(format: "%.3f", v)
        return s.contains(".") ? s : s + "."
    }

    public static func text(_ model: Model, projectName: String) -> String {
        var lines: [String] = []
        var next = 1
        @discardableResult func add(_ body: String) -> Int { lines.append("#\(next)=\(body);"); next += 1; return next - 1 }
        func guid() -> String { str(globalID(UUID())) }

        let origin = add("IFCCARTESIANPOINT((0.,0.,0.))")
        let zDir = add("IFCDIRECTION((0.,0.,1.))"), xDir = add("IFCDIRECTION((1.,0.,0.))")
        let axis = add("IFCAXIS2PLACEMENT3D(#\(origin),#\(zDir),#\(xDir))")
        let ctx = add("IFCGEOMETRICREPRESENTATIONCONTEXT($,'Model',3,1.E-05,#\(axis),$)")
        let body = add("IFCGEOMETRICREPRESENTATIONSUBCONTEXT('Body','Model',*,*,*,*,#\(ctx),$,.MODEL_VIEW.,$)")
        let length = add("IFCSIUNIT(*,.LENGTHUNIT.,.MILLI.,.METRE.)")
        let area = add("IFCSIUNIT(*,.AREAUNIT.,$,.SQUARE_METRE.)")
        let volume = add("IFCSIUNIT(*,.VOLUMEUNIT.,$,.CUBIC_METRE.)")
        let angle = add("IFCSIUNIT(*,.PLANEANGLEUNIT.,$,.RADIAN.)")
        let units = add("IFCUNITASSIGNMENT((#\(length),#\(area),#\(volume),#\(angle)))")
        let project = add("IFCPROJECT(\(guid()),$,\(str(projectName)),$,$,$,$,(#\(ctx)),#\(units))")
        let placement = add("IFCLOCALPLACEMENT($,#\(axis))")
        let site = add("IFCSITE(\(guid()),$,'Tomt',$,$,#\(placement),$,$,.ELEMENT.,$,$,$,$,$)")
        let building = add("IFCBUILDING(\(guid()),$,'Bygning',$,$,#\(placement),$,$,.ELEMENT.,$,$,$)")
        add("IFCRELAGGREGATES(\(guid()),$,$,$,#\(project),(#\(site)))")
        add("IFCRELAGGREGATES(\(guid()),$,$,$,#\(site),(#\(building)))")
        let levels = model.settings.sortedLevels
        var storeys: [Int] = []
        for level in levels {
            storeys.append(add("IFCBUILDINGSTOREY(\(guid()),$,\(str(level.name)),$,$,#\(placement),$,$,.ELEMENT.,\(num(level.elevation)))"))
        }
        if storeys.isEmpty { storeys.append(add("IFCBUILDINGSTOREY(\(guid()),$,'1. etasje',$,$,#\(placement),$,$,.ELEMENT.,0.)")) }
        add("IFCRELAGGREGATES(\(guid()),$,$,$,#\(building),(\(storeys.map { "#\($0)" }.joined(separator: ","))))")
        func storeyIndex(_ z: Double) -> Int {
            var best = 0
            for (i, l) in levels.enumerated() where z >= l.elevation - 100 { best = i }
            return min(best, storeys.count - 1)
        }
        var contained: [[Int]] = Array(repeating: [], count: storeys.count)
        var spaces: [[Int]] = Array(repeating: [], count: storeys.count)

        func faceSet(_ mesh: TriMesh, _ world: Transform) -> Int? {
            guard mesh.triangleCount > 0 else { return nil }
            let pts = mesh.positions.map { world.apply(toPoint: $0) }.map { "(\(num($0.x)),\(num($0.y)),\(num($0.z)))" }
            let list = add("IFCCARTESIANPOINTLIST3D((\(pts.joined(separator: ","))))")
            var tris: [String] = []
            for t in 0..<mesh.triangleCount {
                tris.append("(\(mesh.indices[t * 3] + 1),\(mesh.indices[t * 3 + 1] + 1),\(mesh.indices[t * 3 + 2] + 1))")
            }
            let fs = add("IFCTRIANGULATEDFACESET(#\(list),$,$,(\(tris.joined(separator: ","))),$)")
            let rep = add("IFCSHAPEREPRESENTATION(#\(body),'Body','Tessellation',(#\(fs)))")
            return add("IFCPRODUCTDEFINITIONSHAPE($,$,(#\(rep)))")
        }

        for e in model.drawableEntities where e.id != model.rootID {
            guard var mesh = e.localMesh(), !mesh.isEmpty else { continue }
            if e.content.dimension != nil || e.content.sketch != nil || e.content.image != nil { continue }
            let world = model.worldTransform(of: e.id)
            let z = model.worldBounds(of: e.id).min.z
            let name = str(e.name)
            let entity: String
            switch e.content {
            case .parametric(.wall(let w)):
                mesh = mesh.filteringSlots { $0 <= 2 }
                entity = "IFCWALL"
                // Doors and windows of the wall as their own elements.
                let outlines = WallGenerator.generate(w).openingOutlines
                for (i, o) in w.openings.enumerated() where i < outlines.count {
                    let outline = outlines[i].points.map { world.apply(toPoint: $0) }
                    guard outline.count >= 3 else { continue }
                    let plane = Plane(origin: outline[0], normal: (outline[1] - outline[0]).cross(outline[2] - outline[0]).normalized)
                    let poly = Polygon2(outer: outline.map { plane.to2D($0) }).normalized()
                    let slab = TriMesh.extrude(poly, on: Plane(origin: plane.origin - plane.normal * (w.thickness / 2), normal: plane.normal), height: w.thickness)
                    guard let shape = faceSet(slab, .identity) else { continue }
                    let lp = add("IFCLOCALPLACEMENT(#\(placement),#\(axis))")
                    let id: Int
                    if o.kind == .door {
                        id = add("IFCDOOR(\(guid()),$,\(str("Dør \(Int(o.width))×\(Int(o.height))")),$,$,#\(lp),#\(shape),$,\(num(o.height)),\(num(o.width)),.DOOR.,.SINGLE_SWING_LEFT.,$)")
                    } else {
                        id = add("IFCWINDOW(\(guid()),$,\(str("Vindu \(Int(o.width))×\(Int(o.height))")),$,$,#\(lp),#\(shape),$,\(num(o.height)),\(num(o.width)),.WINDOW.,.SINGLE_PANEL.,$)")
                    }
                    contained[storeyIndex(z + o.sill)].append(id)
                }
            case .parametric(.slab(let s)): entity = s.construction == .worktop ? "IFCFURNITURE" : (s.construction == .finish ? "IFCCOVERING" : "IFCSLAB")
            case .parametric(.roof): entity = "IFCROOF"
            case .parametric(.stair): entity = "IFCSTAIR"
            case .parametric(.railing): entity = "IFCRAILING"
            case .parametric(.cabinet): entity = "IFCFURNITURE"
            case .parametric(.skirting), .parametric(.wallFinish): entity = "IFCCOVERING"
            default: entity = "IFCBUILDINGELEMENTPROXY"
            }
            guard let shape = faceSet(mesh, world) else { continue }
            let lp = add("IFCLOCALPLACEMENT(#\(placement),#\(axis))")
            let tail: String
            switch entity {
            case "IFCWALL": tail = ".STANDARD."
            case "IFCSLAB": tail = ".FLOOR."
            case "IFCCOVERING": tail = e.content.skirting != nil ? ".SKIRTINGBOARD." : (e.content.wallFinish != nil ? ".CLADDING." : ".FLOORING.")
            default: tail = ".NOTDEFINED."
            }
            contained[storeyIndex(z)].append(add("\(entity)(\(guid()),$,\(name),$,$,#\(lp),#\(shape),$,\(tail))"))
        }

        // Rooms.
        for room in model.detectRooms() {
            let i = storeyIndex(room.z)
            let level = levels.indices.contains(i) ? levels[i] : nil
            let height = (levels.indices.contains(i + 1) ? levels[i + 1].elevation : (level?.top ?? room.z + 2400)) - room.z
            let ring = room.polygon.outer
            guard ring.count >= 3 else { continue }
            let pts = (ring + [ring[0]]).map { add("IFCCARTESIANPOINT((\(num($0.x)),\(num($0.y))))") }
            let polyline = add("IFCPOLYLINE((\(pts.map { "#\($0)" }.joined(separator: ","))))")
            let profile = add("IFCARBITRARYCLOSEDPROFILEDEF(.AREA.,$,#\(polyline))")
            let base = add("IFCCARTESIANPOINT((0.,0.,\(num(room.z))))")
            let pos = add("IFCAXIS2PLACEMENT3D(#\(base),#\(zDir),#\(xDir))")
            let solid = add("IFCEXTRUDEDAREASOLID(#\(profile),#\(pos),#\(zDir),\(num(max(100, height))))")
            let rep = add("IFCSHAPEREPRESENTATION(#\(body),'Body','SweptSolid',(#\(solid)))")
            let shape = add("IFCPRODUCTDEFINITIONSHAPE($,$,(#\(rep)))")
            let lp = add("IFCLOCALPLACEMENT(#\(placement),#\(axis))")
            let ann = model.settings.annotation(for: room.polygon, z: room.z)
            let name = ann?.name ?? "Rom \(room.id + 1)"
            let space = add("IFCSPACE(\(guid()),$,\(str(name)),$,$,#\(lp),#\(shape),\(str(ann?.usage.title ?? name)),.ELEMENT.,.INTERNAL.,$)")
            let q = add("IFCQUANTITYAREA('NetFloorArea',$,$,\(num(room.areaSquareMetres)),$)")
            let qp = add("IFCQUANTITYLENGTH('NetPerimeter',$,$,\(num(room.perimeter)),$)")
            let eq = add("IFCELEMENTQUANTITY(\(guid()),$,'Qto_SpaceBaseQuantities',$,$,(#\(q),#\(qp)))")
            add("IFCRELDEFINESBYPROPERTIES(\(guid()),$,$,$,(#\(space)),#\(eq))")
            spaces[i].append(space)
        }
        for (i, s) in storeys.enumerated() {
            if !contained[i].isEmpty { add("IFCRELCONTAINEDINSPATIALSTRUCTURE(\(guid()),$,$,$,(\(contained[i].map { "#\($0)" }.joined(separator: ","))),#\(s))") }
            if !spaces[i].isEmpty { add("IFCRELAGGREGATES(\(guid()),$,$,$,#\(s),(\(spaces[i].map { "#\($0)" }.joined(separator: ","))))") }
        }

        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        let header = """
        ISO-10303-21;
        HEADER;
        FILE_DESCRIPTION(('ViewDefinition [ReferenceView]'),'2;1');
        FILE_NAME(\(str(projectName + ".ifc")),'\(f.string(from: Date()))',(''),(''),'Briscad','Briscad','');
        FILE_SCHEMA(('IFC4'));
        ENDSEC;
        DATA;
        """
        return header + "\n" + lines.joined(separator: "\n") + "\nENDSEC;\nEND-ISO-10303-21;\n"
    }
}
