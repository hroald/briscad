import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation

/// Two small birch pieces for trips in the forest (a gift): a cutting board with a drip groove
/// and a hole for a leather carrying strap, and a salt and spice box with a sliding lid and two
/// compartments. Birch, not oak: closed-grained, no tannin taste, takes hot food; finish with
/// pure linseed or tung oil.
private func roundedRect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ r: Double, seg: Int = 8) -> [Vec2] {
    let r = min(r, (x1 - x0) / 2, (y1 - y0) / 2)
    guard r > 0.01 else { return [Vec2(x0, y0), Vec2(x1, y0), Vec2(x1, y1), Vec2(x0, y1)] }
    var pts: [Vec2] = []
    let corners = [(Vec2(x1 - r, y0 + r), -Double.pi / 2), (Vec2(x1 - r, y1 - r), 0), (Vec2(x0 + r, y1 - r), Double.pi / 2), (Vec2(x0 + r, y0 + r), Double.pi)]
    for (c, a0) in corners {
        for k in 0...seg { let a = a0 + Double.pi / 2 * Double(k) / Double(seg); pts.append(c + Vec2(cos(a), sin(a)) * r) }
    }
    return pts
}

private func circle(_ c: Vec2, _ r: Double, _ n: Int = 32) -> [Vec2] {
    (0..<n).map { k in let a = 2 * Double.pi * Double(k) / Double(n); return c + Vec2(cos(a), sin(a)) * r }
}

private func slab(_ outer: [Vec2], holes: [[Vec2]] = [], z: Double, h: Double) -> TriMesh {
    TriMesh.extrude(Polygon2(outer: outer, holes: holes).normalized(), on: Plane(origin: Vec3(0, 0, z), normal: .unitZ), height: h)
}

/// 250 × 150 × 15 with r15 corners; an 8 mm drip groove 3 deep, 12 in from the edge; a Ø12
/// hole at one end for the strap, inside the groove.
func cuttingBoardMesh() -> TriMesh {
    let L = 250.0, W = 150.0, T = 15.0, r = 15.0
    let gIn = 12.0, gW = 8.0, gD = 3.0, hole = 12.0
    let outline = roundedRect(0, 0, L, W, r)
    let grooveOuter = roundedRect(gIn, gIn, L - gIn, W - gIn, r - gIn + 4)
    let grooveInner = roundedRect(gIn + gW, gIn + gW, L - gIn - gW, W - gIn - gW, max(2, r - gIn - gW + 4))
    let strap = circle(Vec2(gIn + gW + 14, W / 2), hole / 2)
    var board = slab(outline, holes: [strap], z: 0, h: T - gD)
    board.append(slab(outline, holes: [grooveOuter], z: T - gD, h: gD))
    board.append(slab(grooveInner, holes: [strap], z: T - gD, h: gD))
    var m = TriMesh()
    m.appendPart(board, name: "Skjærebrett", length: L, width: W, thickness: T, material: "Bjørk",
                 note: "hjørner r\(Int(r)), dryppspor \(Int(gW)) bredt \(Int(gD)) dypt \(Int(gIn)) inn, hull Ø\(Int(hole)) for reim med senter \(Int(gIn + gW + 14)) fra enden midt på, kantfres r3")
    return m
}

/// 120 × 70 × 45, 8 mm sides: a lid sliding in grooves along the sides and into the closed
/// end, over a lower open end; a 6 mm bottom in a groove; a divider in dados for salt and
/// pepper (or spices).
func spiceBoxMesh() -> TriMesh {
    let L = 120.0, W = 70.0, H = 45.0, t = 8.0
    let g = 4.0                                   // groove depth
    let bz = 4.0, bt = 6.0                        // bottom: 4 above the underside, 6 thick
    let lt = 6.0, lz = H - 4 - lt                 // lid: 6 thick, its top 4 under the sides' top
    let dt = 6.0, dDado = 3.0
    var m = TriMesh()
    for y in [0, W - t] {
        m.appendPart(TriMesh.box(origin: Vec3(0, y, 0), size: Vec3(L, t, H)), name: "Side", length: L, width: H, thickness: t, material: "Bjørk",
                     note: "spor 6×4 for bunn og lokk, not 6×3 for skillevegg, lim i endene")
    }
    m.appendPart(TriMesh.box(origin: Vec3(0, t, 0), size: Vec3(t, W - 2 * t, H)), name: "Ende lukket", length: W - 2 * t, width: H, thickness: t,
                 material: "Bjørk", note: "spor for bunn og lokk")
    m.appendPart(TriMesh.box(origin: Vec3(L - t, t, 0), size: Vec3(t, W - 2 * t, lz)), name: "Ende åpen", length: W - 2 * t, width: lz, thickness: t,
                 material: "Bjørk", note: "lokket glir inn over den, spor for bunn")
    m.appendPart(TriMesh.box(origin: Vec3(t - g, t - g, bz), size: Vec3(L - 2 * t + 2 * g, W - 2 * t + 2 * g, bt)), name: "Bunn",
                 length: L - 2 * t + 2 * g, width: W - 2 * t + 2 * g, thickness: bt, material: "Bjørk", note: "flyter i sporet")
    let lid = slab(roundedRect(t - g, t - g + 0.5, L, W - t + g - 0.5, 0), z: lz, h: lt)
    m.appendPart(lid, name: "Lokk", length: L - t + g, width: W - 2 * t + 2 * g - 1, thickness: lt, material: "Bjørk",
                 note: "skyves inn fra den åpne enden, tommelgrep freset nær enden, 0,5 klaring hver side")
    let mid = L / 2
    m.appendPart(TriMesh.box(origin: Vec3(mid - dt / 2, t - dDado, bz + bt), size: Vec3(dt, W - 2 * t + 2 * dDado, lz - bz - bt)), name: "Skillevegg",
                 length: W - 2 * t + 2 * dDado, width: lz - bz - bt, thickness: dt, material: "Bjørk", note: "i not i sidene, to rom for salt og krydder")
    return m
}

func campKitModel() -> Model {
    var b = TransactionBuilder.standalone(Model())
    var board = Entity(name: "Skjærebrett 250 × 150 × 15", content: .mesh(cuttingBoardMesh())); board.materials = [0: "birch"]
    var box = Entity(name: "Salt- og krydderboks 120 × 70 × 45", transform: .translation(Vec3(300, 40, 0)), content: .mesh(spiceBoxMesh())); box.materials = [0: "birch"]
    b.insert(board)
    b.insert(box)
    b.modifySettings { s in s.levels = [Level(name: "Benk", elevation: 0, height: 300)] }
    return b.model
}
