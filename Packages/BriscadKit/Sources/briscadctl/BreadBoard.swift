import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// A crumb-catching bread board (smuldrebrett), 430 × 230 × 35, in oak (the shop sells it in acacia), after a shop's
/// product photo and its stated outside size: a shallow box (frame round a bottom in a groove)
/// with a loose grid of ten lengthwise slats on three cross battens lying in it, the slats'
/// tops flush with the frame. The crumbs fall between the slats onto the bottom; lift the grid
/// out to empty it. Only the outside size is stated; the wood sizes are read off the photo.
func breadBoardModel() -> Model {
    let L = 430.0, W = 230.0, H = 35.0
    let wall = 12.0                   // frame thickness
    let groove = 6.0, bottomT = 6.0, bottomZ = 4.0
    let play = 2.0                    // round the loose grid
    let slatCount = 10, slatW = 12.0, slatH = 14.0
    let battenW = 20.0
    let innerL = L - 2 * wall, innerW = W - 2 * wall
    let gridL = innerL - 2 * play, gridW = innerW - 2 * play
    let gridZ = bottomZ + bottomT     // the battens rest on the bottom
    let battenH = H - slatH - gridZ
    let gap = (gridW - Double(slatCount) * slatW) / Double(slatCount - 1)

    // Finger-jointed corners, cut on a fixed-comb jig (UJK, template A: 12.5 mm straight cutter,
    // 3/4" bush): fingers as wide as the cutter, laid out centred on the 35 mm height, so the
    // end pieces get the outer fingers (11.25) and the long sides the middle one (12.5). The
    // bottom's groove (z 4–10) then runs through the long sides hidden behind the end pieces'
    // lower finger; in the end pieces it stops short of the ends.
    let finger = 12.5
    let mid0 = (H - finger) / 2, mid1 = mid0 + finger
    let endZones = [(0.0, mid0), (mid1, H)], sideZones = [(mid0, mid1)]
    func f(_ v: Double) -> String { v == v.rounded() ? "\(Int(v))" : String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }
    var box = TriMesh()
    for y in [0, W - wall] {
        var side = TriMesh.box(origin: Vec3(wall, y, 0), size: Vec3(L - 2 * wall, wall, H))
        for x in [0, L - wall] { for (z0, z1) in sideZones { side.append(TriMesh.box(origin: Vec3(x, y, z0), size: Vec3(wall, wall, z1 - z0))) } }
        box.appendPart(side, name: "Langside", length: L, width: H, thickness: wall, material: "Eik",
                       note: "fingerskjøt: tapp \(f(finger)) midt på, utsparing \(f(mid0)) oppe og nede; spor 6 for bunnen \(Int(bottomZ)) over underkant, gjennomgående")
    }
    for x in [0, L - wall] {
        var end = TriMesh.box(origin: Vec3(x, wall, 0), size: Vec3(wall, innerW, H))
        for y in [0, W - wall] { for (z0, z1) in endZones { end.append(TriMesh.box(origin: Vec3(x, y, z0), size: Vec3(wall, wall, z1 - z0))) } }
        box.appendPart(end, name: "Ende", length: W, width: H, thickness: wall, material: "Eik",
                       note: "fingerskjøt: tapper \(f(mid0)) oppe og nede, utsparing \(f(finger)) midt; spor for bunnen stoppes \(Int(wall)) fra endene")
    }
    box.appendPart(TriMesh.box(origin: Vec3(wall - groove + 0.5, wall - groove + 0.5, bottomZ), size: Vec3(innerL + 2 * groove - 1, innerW + 2 * groove - 1, bottomT)),
                   name: "Bunn", length: innerL + 2 * groove - 1, width: innerW + 2 * groove - 1, thickness: bottomT, material: "Eik", note: "flyter i sporet, hjørnene kappes 6 × 6 der endenes spor stopper")

    var grid = TriMesh()
    let gx = wall + play, gy = wall + play
    for i in 0..<slatCount {
        let y = gy + Double(i) * (slatW + gap)
        grid.appendPart(TriMesh.box(origin: Vec3(gx, y, gridZ + battenH), size: Vec3(gridL, slatW, slatH)), name: "Spile", length: gridL, width: slatW, thickness: slatH,
                        material: "Eik", note: "limes og stiftes på tverrlistene")
    }
    for cx in [0.18, 0.5, 0.82].map({ gx + $0 * gridL }) {
        grid.appendPart(TriMesh.box(origin: Vec3(cx - battenW / 2, gy, gridZ), size: Vec3(battenW, gridW, battenH)), name: "Tverrlist", length: gridW, width: battenW, thickness: battenH,
                        material: "Eik")
    }

    var b = TransactionBuilder.standalone(Model())
    let group = b.insert(Entity(name: "Smuldrebrett 430 × 230 × 35", content: .group))
    var e1 = Entity(name: "Smuldrebrett – kasse", content: .mesh(box)); e1.materials = [0: "oak"]
    var e2 = Entity(name: "Smuldrebrett – rist (løs)", content: .mesh(grid)); e2.materials = [0: "oak"]
    b.insert(e1, parent: group)
    b.insert(e2, parent: group)
    b.modifySettings { s in s.levels = [Level(name: "Benk", elevation: 0, height: 600)] }
    return b.model
}
