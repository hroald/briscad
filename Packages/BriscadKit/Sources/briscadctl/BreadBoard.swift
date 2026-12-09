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

    var box = TriMesh()
    for y in [0, W - wall] {
        box.appendPart(TriMesh.box(origin: Vec3(0, y, 0), size: Vec3(L, wall, H)), name: "Langside", length: L, width: H, thickness: wall,
                       material: "Eik", note: "spor \(Int(groove)) for bunnen, \(Int(bottomZ)) over underkant")
    }
    for x in [0, L - wall] {
        box.appendPart(TriMesh.box(origin: Vec3(x, wall, 0), size: Vec3(wall, innerW, H)), name: "Ende", length: innerW, width: H, thickness: wall,
                       material: "Eik", note: "limes mellom langsidene, spor for bunnen")
    }
    box.appendPart(TriMesh.box(origin: Vec3(wall - groove + 0.5, wall - groove + 0.5, bottomZ), size: Vec3(innerL + 2 * groove - 1, innerW + 2 * groove - 1, bottomT)),
                   name: "Bunn", length: innerL + 2 * groove - 1, width: innerW + 2 * groove - 1, thickness: bottomT, material: "Eik", note: "flyter i sporet")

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
    var top = Entity(name: "Benkeplate", content: .parametric(.slab(SlabSpec(outline: [Vec2(-150, -120), Vec2(L + 150, -120), Vec2(L + 150, W + 120), Vec2(-150, W + 120)], thickness: 30, topZ: 0))))
    top.materials = [0: "laminate-grey", 1: "laminate-grey", 2: "laminate-grey"]
    b.insert(top)
    let group = b.insert(Entity(name: "Smuldrebrett 430 × 230 × 35", content: .group))
    var e1 = Entity(name: "Smuldrebrett – kasse", content: .mesh(box)); e1.materials = [0: "oak"]
    var e2 = Entity(name: "Smuldrebrett – rist (løs)", content: .mesh(grid)); e2.materials = [0: "oak"]
    b.insert(e1, parent: group)
    b.insert(e2, parent: group)
    b.modifySettings { s in s.levels = [Level(name: "Benk", elevation: 0, height: 600)] }
    return b.model
}
