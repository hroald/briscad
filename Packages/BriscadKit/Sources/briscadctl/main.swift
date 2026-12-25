import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import BriscadDrawings
import BriscadIO
import BriscadQuantities
import BriscadReports
import BriscadRules
import Foundation

/// Headless helper: fixtures, inspection, later rule checks and cut lists from the terminal.
///
///   briscadctl sample <path.briscad>   write a sample document
///   briscadctl house <path.briscad>    write the three-storey reference house
///   briscadctl julieshouse <path.briscad>  write Julie's house (existing state, from her Rhino model)
///   briscadctl info <path.briscad>     print entity tree
///   briscadctl rooms <path.briscad>    print rooms per level and rule results
///   briscadctl plan <path.briscad> <out.pdf>   export floor plans, one page per level
///   briscadctl dxf <path.briscad> <out-prefix>  export floor plans as DXF (model mm), one file per level
///   briscadctl facades <path.briscad> <out.pdf> four facades
///   briscadctl section <path.briscad> <out.pdf> <north|south|east|west> <distance-mm>
///   briscadctl export <path.briscad> <out.obj|usdz|usda|stl>  3D mesh export
///   briscadctl import-dxf <in.dxf> <out.briscad> [scale]       line work as underlay groups
///   briscadctl report <path.briscad> <out.pdf>  TEK17 compliance report
///   briscadctl cutlist <path.briscad> <out.pdf> cut list with nesting
///   briscadctl sketch <path.briscad>            rough sketch solved to exact walls
///   briscadctl kitchen <layout> <style> <out>   demo room with a preset kitchen
let args = CommandLine.arguments.dropFirst()
guard let command = args.first else {
    print("usage: briscadctl sample|info <path.briscad>")
    exit(2)
}

func sampleModel() -> Model {
    var model = Model()
    var builder = TransactionBuilder.standalone(model)
    let kitchen = builder.insert(Entity(name: "Kjøkken", transform: .translation(Vec3(0, 0, 0)), content: .group))
    var x = 0.0
    for (i, w) in [600.0, 600, 800, 400, 600].enumerated() {
        builder.insert(Entity(name: "Benkeskap \(i + 1)", transform: .translation(Vec3(x, 0, 150)),
                              content: .box(size: Vec3(w, 580, 720))), parent: kitchen)
        x += w
    }
    builder.insert(Entity(name: "Benkeplate", transform: .translation(Vec3(-20, 0, 870)),
                          content: .box(size: Vec3(x + 40, 620, 30))), parent: kitchen)
    builder.insert(Entity(name: "Sokkel", transform: .translation(Vec3(0, 60, 0)),
                          content: .box(size: Vec3(x, 520, 150))), parent: kitchen)
    // Exterior walls as a closed run, a partition, a door and two windows.
    var exterior = WallSpec(points: [Vec2(-600, -300), Vec2(6400, -300), Vec2(6400, 4700), Vec2(-600, 4700)],
                            closed: true, thickness: 250, height: 2400)
    exterior.openings = [
        .window(segment: 0, offset: 3800, width: 1500, height: 1300, sill: 800),
        .window(segment: 2, offset: 2000, width: 1200, height: 1200, sill: 900),
        .door(segment: 3, offset: 1800, width: 1000, height: 2100),
    ]
    builder.insert(Entity(name: "Yttervegg", content: .parametric(.wall(exterior))))
    var partition = WallSpec(points: [Vec2(3400, -300), Vec2(3400, 4700)], thickness: 100, height: 2400)
    partition.openings = [.door(segment: 0, offset: 1500)]
    builder.insert(Entity(name: "Innervegg", content: .parametric(.wall(partition))))
    // Loose sketch geometry: a wall segment with a door opening, drawn the SketchUp way.
    var sketch = SketchMesh()
    sketch.addPolygon([Vec3(0, 1500, 0), Vec3(2400, 1500, 0), Vec3(2400, 1600, 0), Vec3(0, 1600, 0)])
    if let f = sketch.faces.keys.first { sketch.pushPull(f, distance: 2400) }
    if let front = sketch.faces.first(where: { $0.value.normal.isApproximately(Vec3(0, -1, 0)) })?.key {
        _ = front
        sketch.addPolygon([Vec3(600, 1500, 0), Vec3(1500, 1500, 0), Vec3(1500, 1500, 2100), Vec3(600, 1500, 2100)])
        if let door = sketch.faces.first(where: { $0.value.normal.isApproximately(Vec3(0, -1, 0)) && sketch.area(of: $0.key) < 2_000_000 })?.key {
            sketch.pushPull(door, distance: -100)
        }
    }
    builder.setGeometry(model.rootID, sketch)
    model = builder.model
    return model
}

/// Reference house: a three-storey detached house, 13.8 × 8.0 m, transcribed from 1:100
/// plans, section and facades. Every opening comes from the dimension chains: the first
/// row is the width along the wall, the second row the height (doors 100/210, ground
/// floor windows 80/140, second floor glass 230 floor to ceiling, bath windows 80/130).
/// Ground floor 2.40 m + 0.30 m slab, second floor 2.30 m + 0.15 m slab, loft with
/// 1.56 m knee walls under a 30° roof (eave 6.71 m). Origin at the outer south-west
/// corner, x east, y north, mm.
/// "path[@tile][~]": an image or scan folder, optional tile size in mm, "~" for mirrored tiling.
func loadTexture(_ spec: String) throws -> TextureImport.Result {
    var path = spec, mirror = false, tile: Double? = nil
    if path.hasSuffix("~") { mirror = true; path.removeLast() }
    if let at = path.lastIndex(of: "@"), let t = Double(path[path.index(after: at)...]) { tile = t; path = String(path[..<at]) }
    return try TextureImport.load(URL(fileURLWithPath: path), tileSize: tile, mirror: mirror)
}

func houseModel() -> Model {
    // Geometry transcribed from the architect's vector drawings (plans 1:100, section A, four
    // facades). Model x runs east from the west outer face, y north from the south outer face.
    // The drawings' own Y runs south from the north face: y = 8000 − Y.
    var model = Model()
    var b = TransactionBuilder.standalone(model)

    let L1 = 0.0, L2 = 2670.0, L3 = 5120.0           // floor tops (section: 240+30 | 230+15)
    let W = 13800.0, D = 8000.0, T = 250.0
    let c = T / 2
    // Exterior centreline, counter-clockwise from the south-west corner. Segment 0 = south
    // (west→east), 1 = east (south→north), 2 = north (east→west), 3 = west (north→south).
    // Offsets along a segment are measured from its start corner: chain position − 125.
    let outline = [Vec2(c, c), Vec2(W - c, c), Vec2(W - c, D - c), Vec2(c, D - c)]
    let inL = T, inR = W - T, inT = D - T   // inner faces: 250, 13550, 7750
    let o = 50.0                             // partitions overlap into the walls they meet
    // Roof: the section draws the rafters rising 2073 over 4500 (24.7°) although it is
    // labelled 30°; the facades and the gable glazing follow the drawn slope.
    let slope = 2073.0 / 4500.0
    let pitch = atan(slope) * 180 / .pi
    let eave = 1445.0                        // roof underside at the outer face, above L3
    let knee = eave + T * slope              // 1560 at the inner face ("156" in the section)
    let frame = 50.0
    /// Roof underside above L3 at the outer face, for a model y.
    func roofZ(_ y: Double) -> Double { eave + min(y, D - y) * slope }

    func wall(_ name: String, _ pts: [Vec2], closed: Bool = false, t: Double = 100, h: Double, z: Double,
              exterior: Bool = false, openings: [WallOpening] = [], gables: [Int: WallSpec.Gable] = [:]) {
        var spec = WallSpec(points: pts, closed: closed, thickness: t, height: h, baseZ: z, isExterior: exterior)
        spec.openings = openings
        spec.gables = gables
        var e = Entity(name: name, content: .parametric(.wall(spec)))
        // Facade as built (photo): brown impregnated standing boards, black window and door frames.
        // Ground-floor doors are solid black (photo); the upper doors are glazed.
        if exterior { e.materials = [1: "dobbelfals-brun", 2: "dobbelfals-brun", 4: "paint-black", 5: "paint-black", 6: "paint-black"] }   // glazed doors
        b.insert(e)
    }
    func win(_ seg: Int, at chain: Double, w: Double, h: Double, sill: Double, shape: OpeningShape = .rectangle,
             transoms: [Double] = [], mullions: [Double] = []) -> WallOpening {
        WallOpening(kind: .window, segment: seg, offset: chain - c, width: w, height: h, sill: sill, shape: shape,
                    mullions: mullions, transoms: transoms)
    }
    func door(_ seg: Int, at chain: Double, w: Double, h: Double = 2100, hinge: WallOpening.Hinge = .left, mullions: [Double] = [], glazed: Bool = false) -> WallOpening {
        var o = WallOpening(kind: .door, segment: seg, offset: chain - c, width: w, height: h, sill: 0, hinge: hinge, mullions: mullions)
        o.glazed = glazed
        return o
    }
    /// Loft window under the roof slope between two model y positions on the east (seg 1) or
    /// west (seg 3) gable; the top follows the rafters, with a peak where the ridge crosses.
    func gableWin(_ seg: Int, y0: Double, y1: Double, transoms: [Double] = []) -> WallOpening {
        let sill = frame
        let hA = roofZ(y0) - sill - frame, hB = roofZ(y1) - sill - frame
        // Segment 1 runs south→north (left = y0 side); segment 3 runs north→south (left = y1 side).
        let (left, right) = seg == 1 ? (hA, hB) : (hB, hA)
        let chain = seg == 1 ? y0 : D - y1
        let w = y1 - y0
        let shape: OpeningShape
        if y0 < D / 2 && y1 > D / 2 {
            let peakFrom = seg == 1 ? (D / 2 - y0) / w : (y1 - D / 2) / w
            shape = .gable(leftHeight: left, rightHeight: right, peak: peakFrom)
        } else {
            shape = .trapezoid(leftHeight: left, rightHeight: right)
        }
        return WallOpening(kind: .window, segment: seg, offset: chain - c, width: w,
                           height: max(left, right, roofZ(D / 2) - sill - frame), sill: sill, shape: shape, transoms: transoms)
    }

    // ---- 1. etasje (wall height 2370, slab 300 above) ----
    // South facade: windows 800 × 1400 with the sill at 870; doors 1000 × 2100.
    wall("Yttervegg 1. etg", outline, closed: true, t: T, h: L2 - L1 - 300, z: L1, exterior: true, openings: [
        door(0, at: 252, w: 1000),                          // inngangsdør, ytter gang
        win(0, at: 2401, w: 800, h: 1400, sill: 870),       // sov 1
        win(0, at: 6131, w: 800, h: 1400, sill: 870),       // sov 2
        win(0, at: 7750, w: 1100, h: 1400, sill: 870),      // stue; 1100 wide (drawn 800) for daylight ≥ 10 % once the future bedroom is walled off (TEK17 § 13-7)
        door(0, at: 9081, w: 1000, glazed: true),           // terrassedør stue, glazed (photo)
        win(0, at: 11281, w: 900, h: 1400, sill: 870),      // fremtidig sov; 900 wide (drawn 800) for daylight ≥ 10 % (TEK17 § 13-7)
        win(3, at: 5650, w: 1200, h: 1400, sill: 870, mullions: [600]),   // ytter gang, vestvegg (5650–6850 from north); built as two casements
    ])
    let h1 = L2 - L1 - 300
    // Corridor wall (Y 3950–4050) across the whole width: five openings, the living room's a 2000 double door.
    wall("Innervegg gang 1. etg", [Vec2(inL - o, 4000), Vec2(inR + o, 4000)], h: h1, z: L1, openings: [
        WallOpening(kind: .door, segment: 0, offset: 875 - (inL - o), width: 900, height: 2100, sill: 0, hinge: .left),   // ytter gang → entry (X 875–1775), in line with the WC door; hinged west, clear of the wardrobe
        .door(segment: 0, offset: 3608 - inL + o, width: 900),    // sov 1
        .door(segment: 0, offset: 6151 - inL + o, width: 900),    // sov 2
        .door(segment: 0, offset: 8151 - inL + o, width: 2000),   // stue, dobbel
    ])
    // Front rooms: ytter gang | sov 1 | sov 2 | stue | future bedroom.
    // Owner: an ordinary 100 partition (drawn 250), in line with the entry and WC walls.
    wall("Vegg ytter gang/sov 1", [Vec2(1875, inL - o), Vec2(1875, 4000)], h: h1, z: L1)   // ends at the corridor wall's centre: no overlap with the entry wall
    wall("Vegg sov 1/sov 2", [Vec2(4700, inL - o), Vec2(4700, 4000 + o)], h: h1, z: L1)
    wall("Vegg sov 2/stue", [Vec2(7300, inL - o), Vec2(7300, 4000 + o)], h: h1, z: L1)
    // Owner's sketch (2026-11-28): the future bedroom walled off from the living room, with a
    // door at the north end (Y 2900–3700).
    wall("Vegg stue/fremt. sov", [Vec2(11030, inL - o), Vec2(11030, 4000 + o)], h: h1, z: L1,
         openings: [.door(segment: 0, offset: 2900 - (inL - o), width: 800)])
    // Vask/tek south wall (Y 2545–2645) from the west wall to the stair, doors from the hall and the gang.
    // Owner's sketch: the WC (X 250–1825) gets its door from the entry; vask/tek has one door,
    // from the gang further east (the owner removed the western one: do not add it back).
    wall("Innervegg vask/tek", [Vec2(inL - o, 5405), Vec2(6745, 5405)], h: h1, z: L1, openings: [
        WallOpening(kind: .door, segment: 0, offset: 875 - (inL - o), width: 900, height: 2100, sill: 0, hinge: .left),   // WC, from the entry (X 875–1775), in line with the entry door; hinged west so it opens clear of the basin
        .door(segment: 0, offset: 5101 - inL + o, width: 900),
    ])
    wall("Trappevegg vest 1. etg", [Vec2(6745, 5405 - o), Vec2(6745, inT + o)], h: h1, z: L1)
    // Owner (2026-11-28): the entry's wall to the gang sits in line with the WC wall
    // (X 1825–1925), its door moved back towards the WC and the main entrance (Y 4250–5150);
    // the strip east of it is part of the gang.
    wall("Vegg entré/gang", [Vec2(1875, 4000), Vec2(1875, 5405 + o)], h: h1, z: L1,
         openings: [WallOpening(kind: .door, segment: 0, offset: 250, width: 900, height: 2100, sill: 0, opensToLeft: false)])   // opens into the gang, clear of the other entry doors
    // Owner's sketch: a wall in line with the ytter gang/sov 1 wall's west face (X 1825–1925)
    // from vask/tek's wall to the north wall, closing the WC off from vask/tek (the WC's
    // washbasin goes on it). South of it the entry (where the wardrobe was) runs to the
    // entry/gang wall below.
    wall("Vegg WC/vask", [Vec2(1875, 5405 - o), Vec2(1875, inT + o)], h: h1, z: L1)
    // Stair east wall (X 9800–9900, Y 250–1350) and the shower nook south wall (Y 1250–1350).
    wall("Trappevegg øst 1. etg", [Vec2(9850, inT + o), Vec2(9850, 6700 - o)], h: h1, z: L1)
    wall("Nisjevegg dusj", [Vec2(9850 - o, 6700), Vec2(10850 + o, 6700)], h: h1, z: L1)   // the niche's south side
    // Bath west wall (X 10800–10900) from the corridor wall up to the shower niche, with the
    // bath door (Y 2201–3101). The niche (X 9900–10800, Y 250–1250) is open to the bath; the
    // drawing's dashed line there is a shower screen, not a wall.
    // Owner's sketch: the bath split in two by a wall at Y 5700 (X 10900–13550): the north
    // bath keeps the tub and the shower niche and gets its own door (Y 5800–6600); the south
    // part is a bod with a door from the gang (Y 4850–5650).
    wall("Badvegg 1. etg", [Vec2(10850, 4000 - o), Vec2(10850, 6700 + o)], h: h1, z: L1, openings: [
        .door(segment: 0, offset: 4850 - (4000 - o), width: 800),
        .door(segment: 0, offset: 5800 - (4000 - o), width: 800),
    ])
    wall("Vegg bad/bad", [Vec2(10850 + o, 5700), Vec2(inR + o, 5700)], h: h1, z: L1)

    // Sanitary fittings on the ground floor, where the owner's sketch puts them. Each hangs on
    // a wall face: `at` is the middle of its back on that face, `facing` points into the room.
    func fixture(_ name: String, _ kind: SanitarySpec.Kind, at c: Vec2, facing f: Vec2, width: Double? = nil, depth: Double? = nil, z: Double = L1,
                 screen: SanitarySpec.ScreenSide? = nil, walkIn: Bool? = nil) {
        let spec = SanitarySpec(kind: kind, width: width, depth: depth, screen: screen, walkIn: walkIn)
        let angle = atan2(f.x, -f.y)                       // local +y (towards the wall) = −facing
        let back = Vec2(spec.width / 2, spec.depth)
        let rb = Vec2(back.x * cos(angle) - back.y * sin(angle), back.x * sin(angle) + back.y * cos(angle))
        let o = c - rb
        b.insert(Entity(name: name, transform: .translation(Vec3(o.x, o.y, z)) * .rotation(angle: angle, axis: .unitZ),
                        content: .parametric(.sanitary(spec))))
    }
    // WC with shower (X 250–1825, Y 5455–7700), owner's layout: the shower across the north end
    // (Y 6900–7700) behind glass with a hinged door at its east end, swinging out over the
    // free east side; toilet and basin together on the west wall, clear of both doors (the
    // room door is hinged on the west and stands open along X 875, 85 from the fittings).
    fixture("Dusj WC", .shower, at: Vec2((inL + 1825) / 2, inT), facing: Vec2(0, -1), width: 1825 - inL, depth: 800, screen: .front)
    fixture("Toalett WC", .toilet, at: Vec2(inL, 5900), facing: Vec2(1, 0))
    fixture("Servant WC", .washbasin, at: Vec2(inL, 6550), facing: Vec2(1, 0), width: 450, depth: 350)
    // Owner: a wardrobe along the entry's west wall (X 250–850, Y 4050–5355), clear of the
    // two doors (both X 875–1775).
    b.insert(Entity(name: "Garderobe entré", transform: .translation(Vec3(inL + 600, 4050, L1)) * .rotation(angle: .pi / 2, axis: .unitZ),
                    content: .parametric(.cabinet(CabinetSpec(kind: .wardrobe, width: 5355 - 4050, depth: 600)))))
    // North bath: tub along the north wall in the east corner, toilet on the east wall, basin
    // on the new dividing wall, shower in the niche.
    fixture("Badekar", .bathtub, at: Vec2(inR - 850, inT), facing: Vec2(0, -1))
    fixture("Toalett bad", .toilet, at: Vec2(inR, 6600), facing: Vec2(-1, 0))      // between the vanity and the tub
    fixture("Baderomsinnredning bad", .washbasin, at: Vec2(12400, 5750), facing: Vec2(0, 1), width: 1000, depth: 500)   // owner: a 1000 vanity with drawers
    fixture("Dusj bad", .shower, at: Vec2(10350, inT), facing: Vec2(0, -1), depth: 1000, screen: .right)   // fills the niche; glass on its open east side
    // The room south of the bath (X 10900–13550, Y 4050–5650) is a bod: no fittings.

    // ---- 2. etasje (wall height 2300, slab 150 above) ----
    let h2 = L3 - L2 - 150
    wall("Yttervegg 2. etg", outline, closed: true, t: T, h: h2, z: L2, exterior: true, openings: [
        // The glass corner: the south pane runs from x = 100 and the west pane to 97 from the
        // corner, leaving a 100 × 100 post; the openings run into the mitre.
        win(0, at: 100, w: 1760, h: h2, sill: 0),            // hjørnevindu sør (100–1900), 40 mullion
        win(0, at: 1920, w: 1180, h: h2, sill: 0),           // 1900–3100
        door(0, at: 4455, w: 2500, h: h2, mullions: [1250], glazed: true), // terrassedør 2500 × 2300, two leaves
        win(0, at: 7500, w: 800, h: 1300, sill: 900),        // bad
        win(0, at: 10740, w: 800, h: 1300, sill: 900),       // bad / garderobe
        win(1, at: 4050, w: 1000, h: 2000, sill: 0, transoms: [983]),   // sov, østvegg (Y 2950–3950), transom at 983
        door(3, at: 2950, w: 1000, h: h2, glazed: true),     // kjøkkendør vest (Y 2950–3950), glazed (photo)
        win(3, at: 4053, w: 2180, h: h2, sill: 0),           // Y 4053–6253, 40 mullion
        win(3, at: 6273, w: 1630, h: h2, sill: 0),           // Y 6253–7903: hjørnevindu vest
    ])
    // Stair/bedroom wall (X 9800–9900) the full depth, bedroom door at Y 2101–3001.
    wall("Innervegg trapp/sov 2. etg", [Vec2(9850, inL - o), Vec2(9850, inT + o)], h: h2, z: L2,
         openings: [.door(segment: 0, offset: 4999 - inL + o, width: 900)])
    // Bedroom south wall (Y 3945–4045): bath door (X 10750–11650) and wardrobe door (X 12350–13150).
    wall("Innervegg sov 2. etg", [Vec2(9850 - o, 4005), Vec2(inR + o, 4005)], h: h2, z: L2, openings: [
        .door(segment: 0, offset: 900 + o, width: 900),
        .door(segment: 0, offset: 2500 + o, width: 800),
    ])
    wall("Garderobevegg vest", [Vec2(11900, 4005 + o), Vec2(11900, 1500 - o)], h: h2, z: L2)
    wall("Garderobevegg sør", [Vec2(11900 - o, 1500), Vec2(inR + o, 1500)], h: h2, z: L2)
    // Second-floor bath as in the architect's plan (vectors): a 1200 vanity on the stair wall
    // (Y 2155–3355), the toilet on the same wall at Y 1110, and a walk-in shower filling the
    // alcove under the wardrobe (X 11950–13550, Y 250–1450) with the head on the wardrobe's
    // south wall (X 12750); glass with a door on its open west side (owner).
    fixture("Dusj bad 2. etg", .shower, at: Vec2(12750, 1450), facing: Vec2(0, -1), width: 1600, depth: 1200, z: L2, screen: .left)
    fixture("Toalett bad 2. etg", .toilet, at: Vec2(9900, 1110), facing: Vec2(1, 0), z: L2)
    fixture("Baderomsinnredning bad 2. etg", .washbasin, at: Vec2(9900, 2755), facing: Vec2(1, 0), width: 1200, depth: 500, z: L2)
    // Kitchen end wall by the stair well (X 6695–6795, Y 250–2647).
    wall("Kjøkkenvegg øst", [Vec2(6745, inT + o), Vec2(6745, 5353)], h: h2, z: L2)

    // ---- 3. etasje: knee walls 1560 inside, gables east and west up to the ridge at y = 4000 ----
    let segLen = D - 2 * c                               // 7750 along the gable walls
    let ridge = knee + segLen / 2 * slope                // wall apex, parallel to the rafters
    wall("Yttervegg 3. etg", outline, closed: true, t: T, h: knee, z: L3, exterior: true, openings: [
        // South: the glass corner continues up to the eave (100–1900, 1900–3100).
        win(0, at: 100, w: 1760, h: eave - 2 * frame, sill: frame),
        win(0, at: 1920, w: 1180, h: eave - 2 * frame, sill: frame),
        // East gable, from the south: 1950–2950 | 2950–3950 | post at the ridge | 4050–5050.
        gableWin(1, y0: 1950, y1: 2930, transoms: [1013 - frame]),   // transom at 1013 above the floor
        gableWin(1, y0: 2970, y1: 3950, transoms: [1013 - frame]),
        gableWin(1, y0: 4050, y1: 5050, transoms: [1013 - frame]),
        // West gable, from the north: 2951–3951 | post at the ridge | 4051–6251 | 6251–7901.
        // As built (photo): the left and middle panes have two transoms, the right one.
        gableWin(3, y0: D - 3951, y1: D - 2951, transoms: [1013 - frame, 2026 - frame]),
        gableWin(3, y0: D - 6231, y1: D - 4051, transoms: [1013 - frame, 2026 - frame]),
        gableWin(3, y0: D - 7903, y1: D - 6271, transoms: [1013 - frame]),
    ], gables: [
        1: .init(ridgeOffset: segLen / 2, ridgeHeight: ridge),
        3: .init(ridgeOffset: segLen / 2, ridgeHeight: ridge),
    ])
    // The south slope continues 2 m over the terrace east of x = 3400 (section and south facade).
    b.insert(Entity(name: "Tak", content: .parametric(.roof(RoofSpec(
        origin: Vec2(0, 0), size: Vec2(W, D), ridgeAlongX: true, eaveHeight: eave, baseZ: L3, pitch: pitch,
        overhang: 500, thickness: 250, eaveExtension: .init(side: 0, from: 3400, to: W + 500, extra: 2000),   // the gable overhang carries on over the terrace
        rainwater: .init(downpipeBottomZ: 0, columnLine: 1875, columnPositions: [4026, 7259, 10592, 13676]),
        vergeBoardDepth: 30)))))

    // Floors. Ground slab in concrete; joist floors above with openings for the stair
    // wells and the double-height void over the living room (OPENT on the loft plan).
    let footprint = [Vec2(0, 0), Vec2(W, 0), Vec2(W, D), Vec2(0, D)]
    b.insert(Entity(name: "Gulv 1. etg", content: .parametric(.slab(SlabSpec(outline: footprint, thickness: 300, topZ: L1, construction: .concrete)))))
    b.insert(Entity(name: "Dekke 2. etg", content: .parametric(.slab(SlabSpec(outline: footprint, holes: [
        // Stair well 1→2: the plan 2 opening runs from the stair wall's face (X 6800) to X 9800,
        // Y 250–1900; the stair itself starts at X 6950 (dashed outline on plan 1).
        [Vec2(6800, 7750), Vec2(9800, 7750), Vec2(9800, 6100), Vec2(6800, 6100)],
    ], thickness: 300, topZ: L2)))))
    // 2→3 (TEK17): 1200 wide (owner, 2026-11-28; two straight steps at the foot so the wider
    // turn doesn't push the top past the storage's north wall), widened on the left going up (north, then west), handrails on
    // both sides (wall-mounted on the outer walls, balusters on the open side), 14 risers of
    // 175 and going 289 (2R + G = 639). The outer corner stays in the south-east corner.
    let g23 = 289.0, wl23 = 400.0, w23 = 1200.0
    let uSq23 = 1.5 * g23 - wl23 * .pi / 4
    let stair23 = StairSpec(kind: .lShapedWinder, origin: Vec2(9800 - w23 - uSq23 - 2 * g23, inL), direction: 0, turnsLeft: true, baseZ: L2, totalRise: L3 - L2,
                            width: w23, riserCount: 14, going: g23, firstFlightSteps: 2, handrailLeft: true, handrailRight: true,
                            winderCount: 3, walkingLineOffset: wl23, balusters: true, wallRight: true, stringerStyle: .cut)
    // The loft opening runs to where the last riser meets the loft floor.
    let stairEnd23 = StairGenerator.generate(stair23).treads.flatMap(\.polygon.outer).map(\.y).max() ?? 3500
    let openW23 = stair23.origin.x + g23            // the loft floor's edge over the first tread's back
    b.insert(Entity(name: "Dekke 3. etg", content: .parametric(.slab(SlabSpec(outline: footprint, holes: [
        // Opent over stue (drawn X 250–6750): its east edge is set at the kitchen end wall's
        // west face (X 6695) so the loft floor bears on the whole wall.
        [Vec2(250, 1800), Vec2(6695, 1800), Vec2(6695, 6100), Vec2(250, 6100)],
        // Trappeåpning 2.–3. etg: over the flight and the turn, and west over the second
        // bottom step too (headroom 2 m over every tread), an L.
        [Vec2(openW23, 250), Vec2(9800, 250), Vec2(9800, stairEnd23), Vec2(9800 - w23, stairEnd23), Vec2(9800 - w23, 250 + w23), Vec2(openW23, 250 + w23)],
    ], thickness: 150, topZ: L3)))))

    // Stairs. 1→2: a half-turn winder, 1000 wide: up the east side of the well (X 8800–9800)
    // from Y 1900, twelve turning treads fanning around the 850 × 650 core, back down the
    // west side (X 6950–7950) to the floor edge at Y 1900. 15 risers of 178, going 289 along
    // a walking line 450 from the inner edge. One straight tread at each end.
    b.insert(Entity(name: "Trapp 1.–2. etg", content: .parametric(.stair(StairSpec(
        kind: .uShapedWinder, origin: Vec2(9800, 6100), direction: .pi / 2, turnsLeft: true, baseZ: L1, totalRise: L2 - L1,
        width: 1000, riserCount: 15, going: 283.5, firstFlightSteps: 1, handrailLeft: true, handrailRight: true,
        winderCount: 12, walkingLineOffset: 450, flightGap: 850, balusters: true, wallRight: true,
        secondFlightWidth: 1150)))))   // TEK17: going 283.5 gives 2R + G = 639.5; the arriving flight reaches the wall (X 6800)
    // Oak shelving on the storage wall facing the living room: uprights 1.9 m high, five
    // shelves running past the end uprights. Fronts face west.
    // Storage under the loft stair and one continuous oak slat wall along the stair's side.
    // Behind the slats a knee wall follows the stair's underside (closing the storage), a wall
    // with a 700 door closes the tall north end, and a low wall under the turning treads the
    // south end. The slat wall runs floor to ceiling from the stair foot to the storage's north
    // wall and guards the stair (gaps 70, not climbable); the stair's handrail is on its inside.
    // The knee wall stands in under the stair, beside its cut stringer (45), so from above the
    // slats meet the treads' edge with no wall top showing between them. Its top follows a line
    // at the flight's pitch 50 under every tread above it (the winders included).
    let treads23 = StairGenerator.generate(stair23).treads
    let bodX = 9800 - w23 + 45 + 5 + 50           // knee wall centre: beside the stringer, under the treads
    let bodY0 = inL + w23, bodY1 = 4005 + o, pitch23 = 175.0 / 289.0
    var bodOff = Double.infinity
    for x in [bodX - 50, bodX + 50] {
        for y in stride(from: bodY0, through: bodY1, by: 10) {
            for t in treads23 where Polygon2(outer: t.polygon.outer).contains(Vec2(x, y)) {
                bodOff = min(bodOff, t.top - L2 - 50 - pitch23 * y)
            }
        }
    }
    let bodH0 = bodOff + pitch23 * bodY0, bodH1 = min(h2, bodOff + pitch23 * bodY1)
    // The slats (32 × 64, the 64 across the line, centred on it) stand 3 mm off the stair's
    // open edge.
    let slatX = 9800 - w23 - 3 - 32
    wall("Bodvegg vest", [Vec2(bodX, bodY0), Vec2(bodX, bodY1)], h: bodH0, z: L2,
         gables: [0: .init(ridgeOffset: bodY1 - bodY0, ridgeHeight: bodH1)])
    wall("Bodvegg nord", [Vec2(slatX + 32, 4005), Vec2(9850 - o, 4005)], h: h2, z: L2, openings: [
        .door(segment: 0, offset: 250, width: 700),
    ])
    wall("Bodvegg under trapp", [Vec2(slatX + 32, inL + w23), Vec2(9850 - o, inL + w23)], h: 300, z: L2)
    // The slats turn the corner along the open side of the bottom step and, where the stair
    // is low, are cut along its pitch 1000 above the treads (≥ 900 above the nosing line
    // everywhere, TEK17 § 12-17) under an oak cap rail; higher up they reach the ceiling.
    let firstTread = treads23.first.map { BBox(points: $0.polygon.outer.map { Vec3($0.x, $0.y, 0) }) }
    let slatPath = [Vec2((firstTread?.min.x ?? slatX - 300) + 20, inL + w23 + 40), Vec2(slatX, inL + w23 + 40), Vec2(slatX, 4005 + o)]
    // The slat wall guards the stair's open (left) side: the stair's inner handrail runs on
    // round the corner along it, fixed to the slats, with no posts or balusters of its own.
    var stair23Guarded = stair23
    stair23Guarded.guards = []
    for i in 0..<(slatPath.count - 1) {
        let p = slatPath[i], q = slatPath[i + 1]
        let d: Vec2 = (q - p).normalized * 40, n: Vec2 = d.perpendicular
        let ring: [Vec2] = [p - d - n, q + d - n, q + d + n, p - d + n]
        stair23Guarded.guards.append(ring)
    }
    // The inner handrail on the slats' inside face (half the 64 slat + 40 clear + half the 40
    // rail), turning the corner with them along the bottom step.
    let railIn = 32.0 + 40 + 20
    stair23Guarded.leftRailPath = [Vec2(slatPath[0].x + 40, slatPath[0].y - railIn), Vec2(slatX + railIn, slatPath[0].y - railIn),
                                   Vec2(slatX + railIn, stairEnd23 - 40)]
    b.insert(Entity(name: "Trapp 2.–3. etg", content: .parametric(.stair(stair23Guarded))))
    var rake: [Vec2] = []
    do {
        // Which tread each point along the path is beside, then a line through the middle
        // of each tread's stretch (so the cut runs parallel to the pitch, not in steps).
        var groups: [(tread: Int, from: Double, to: Double)] = []
        var d = 0.0
        for i in 0..<(slatPath.count - 1) {
            let a = slatPath[i], c = slatPath[i + 1], len = a.distance(to: c)
            var s = 0.0
            while s <= len {
                let p = a + (c - a) * (s / len)
                let near = treads23.indices.map { ($0, Polygon2(outer: treads23[$0].polygon.outer).distanceToBoundary(p)) }
                    .filter { $0.1 <= 250 }.min { $0.1 < $1.1 }
                if let (t, _) = near {
                    if let last = groups.last, last.tread == t { groups[groups.count - 1].to = d + s }
                    else { groups.append((t, d + s, d + s)) }
                }
                s += 25
            }
            d += len
        }
        var pts = groups.map { Vec2(($0.from + $0.to) / 2, treads23[$0.tread].top - L2 + 1000) }
        if let f = pts.first { pts.insert(Vec2(0, f.y), at: 0) }
        if let l = pts.last, l.y < h2 { pts.append(Vec2(l.x + 289 * (h2 - l.y) / 175, h2)) }
        // One straight line at the flight's pitch, lifted until it is at least 1000 above
        // every tread (the winders included), from the stair foot to the ceiling.
        let m = 175.0 / 289.0
        let off = pts.map { $0.y - m * $0.x }.max() ?? 1000
        rake = [Vec2(0, off), Vec2((h2 - off) / m, h2)]
    }
    b.insert(Entity(name: "Spilevegg eik", content: .parametric(.railing({
        var r = RailingSpec(path: slatPath, baseZ: L2, height: h2, infill: .slatWall, location: .stair, fallHeight: L3 - L2)
        r.rake = rake
        return r
    }()))))
    // The loft opening's west edge: the same oak slats with a cap as its east side.
    b.insert(Entity(name: "Rekkverk trapp hems vest", content: .parametric(.railing(RailingSpec(
        path: [Vec2(openW23 - 40, 250), Vec2(openW23 - 40, 250 + w23 + 40), Vec2(9800 - w23 - 40, 250 + w23 + 40), Vec2(9800 - w23 - 40, stairEnd23)],
        baseZ: L3, height: 1000,
        infill: .slatWall, location: .gallery, fallHeight: L3 - L2)))))

    // Loft ceiling lined with slat panels (spilepanel eik), just under the roof and inside the
    // walls; the slats run down the slope.
    var ceiling3 = Entity(name: "Himling spilepanel 3. etg", content: .parametric(.roof(RoofSpec(
        origin: Vec2(T, T), size: Vec2(W - 2 * T, D - 2 * T), ridgeAlongX: true, eaveHeight: eave - 1 + T * slope - 12, baseZ: L3, pitch: pitch,
        overhang: 0, thickness: 12))))
    ceiling3.materials = [0: "spilepanel-eik", 1: "spilepanel-eik", 2: "spilepanel-eik"]
    b.insert(ceiling3)

    // Structure seen on site: a glulam ridge beam (140 × 405) along the whole roof, gable to
    // gable, under the ridge, carried mid-house by a post (2 × 48 × 198) standing on the
    // second floor at the open void's east edge and rising past the loft floor to the beam.
    let ridgeUnderside = L3 + eave + (D / 2) * slope
    var ridgeBeam = Entity(name: "Mønebjelke limtre 140×405", transform: .translation(Vec3(T / 2, D / 2 - 70, ridgeUnderside - 405)), content: .box(size: Vec3(W - T, 140, 405)))   // bears in the gable walls, hidden behind the cladding
    ridgeBeam.materials = [0: "paint-black"]   // painted black like the columns
    b.insert(ridgeBeam)
    // The 198 side runs along the beam (east–west), the 96 side across it.
    var post23 = Entity(name: "Søyle under mønebjelke", transform: .translation(Vec3(6750 - 99, D / 2 - 48, L2)),
                        content: .box(size: Vec3(198, 96, ridgeUnderside - 405 - L2)))
    post23.materials = [0: "pine"]
    b.insert(post23)

    // Terrain from Snitt-A and the photos: the house is set into a slope. The ground is at
    // about the ground floor (100 below) along the front (south); along the back (north) the
    // fill reaches 2150 above the ground floor at the wall and keeps rising away from the house
    // (about 2480 at 3.8 m out, 1 : 11.5); along the gables it rises evenly from front to back.
    let groundFront = -100.0, groundBack = 2150.0, backSlope = 330.0 / 3800
    func ground(_ x: Double, _ y: Double) -> Double {
        if y <= 0 { return groundFront }
        if y >= D { return groundBack + backSlope * min(y - D, 10000) }
        // Even along the west gable; steeper on the east, reaching the back level halfway.
        let u = min(1, max(0, x / W)), reach = 1 - 0.5 * u
        return groundFront + (groundBack - groundFront) * min(1, (y / D) / reach)
    }
    var terrainMesh = TriMesh()
    func knots(_ a: Double, _ b: Double, _ keep: [Double]) -> [Double] {
        var k = Set(stride(from: a, through: b, by: 500).map { $0 })
        for x in keep { k.insert(x) }
        return k.sorted()
    }
    let xs = knots(-10000, W + 10000, [0, W]), ys = knots(-12000, D + 10000, [0, D])
    // One shared vertex per grid point (smooth normals, so the grid lines stay soft).
    let nx = xs.count, ny = ys.count
    for yi in 0..<ny { for xi in 0..<nx { terrainMesh.positions.append(Vec3(xs[xi], ys[yi], ground(xs[xi], ys[yi]))) } }
    terrainMesh.normals = Array(repeating: Vec3.zero, count: terrainMesh.positions.count)
    for xi in 0..<(nx - 1) {
        for yi in 0..<(ny - 1) {
            if xs[xi] >= 0, xs[xi + 1] <= W, ys[yi] >= 0, ys[yi + 1] <= D { continue }    // under the house
            let a = UInt32(yi * nx + xi), b = a + 1, c = a + UInt32(nx) + 1, d2 = a + UInt32(nx)
            terrainMesh.indices += [a, b, c, a, c, d2]
        }
    }
    for t in stride(from: 0, to: terrainMesh.indices.count, by: 3) {
        let ia = Int(terrainMesh.indices[t]), ib = Int(terrainMesh.indices[t + 1]), ic = Int(terrainMesh.indices[t + 2])
        let n = (terrainMesh.positions[ib] - terrainMesh.positions[ia]).cross(terrainMesh.positions[ic] - terrainMesh.positions[ia])
        for v in [ia, ib, ic] { terrainMesh.normals[v] = terrainMesh.normals[v] + n }
    }
    terrainMesh.normals = terrainMesh.normals.map { $0.length < 1e-9 ? Vec3.unitZ : $0.normalized }
    var terrain = Entity(name: "Terreng", content: .mesh(terrainMesh))
    terrain.materials = [0: "grass"]
    b.insert(terrain)
    // Natural-stone plinth (grunnmur) round the footprint, 20 in front of the cladding, as
    // built (photo): along the back it stands 300 above the fill (2450); on both gables it
    // steps on the west gable, high from the back to just north of the ground-floor window
    // (Y 2600), then a low band under the window sills (800) to the front corner; along the
    // front it stops at the ground floor.
    let plinthHigh = groundBack + 300, plinthLow = 800.0, plinthStepY = 2600.0
    let plinthSides: [(String, Vec2, Vec2, [(Double, Double)])] = [   // (distance along, top)
        ("Grunnmur sør", Vec2(-20, -20), Vec2(W + 20, -20), [(0, 0), (W + 40, 0)]),
        // East gable (photo): only a narrow strip, 200 above the ground, following the slope.
        ("Grunnmur øst", Vec2(W + 20, -20), Vec2(W + 20, D + 20),
         stride(from: 0.0, through: D + 40, by: (D + 40) / 32).map { ($0, max(0, ground(W, $0 - 20) + 200)) }),
        ("Grunnmur nord", Vec2(W + 20, D + 20), Vec2(-20, D + 20), [(0, plinthHigh), (W + 40, plinthHigh)]),
        ("Grunnmur vest", Vec2(-20, D + 20), Vec2(-20, -20),
         [(0, plinthHigh), (D - plinthStepY, plinthHigh), (D - plinthStepY, plinthLow), (D + 40, plinthLow)]),
    ]
    for (name, a, c, profile) in plinthSides {
        var m = TriMesh()
        let len = a.distance(to: c), dir = (c - a) / len, out = Vec2(dir.y, -dir.x)    // outward for this winding
        func quad(_ q: [Vec3], _ n: Vec3) {
            let base = UInt32(m.positions.count)
            m.positions += q; m.normals += Array(repeating: n, count: 4)
            m.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        for k in 0..<(profile.count - 1) {
            let (d0, z0) = profile[k], (d1, z1) = profile[k + 1]
            let p0 = a + dir * d0, p1 = a + dir * d1
            let i0 = p0 - out * 20, i1 = p1 - out * 20
            if d1 - d0 < 1e-6 {
                // A step: its end face, the 20 thickness wide, facing the lower side.
                let lo = min(z0, z1), hi = max(z0, z1), face = z1 > z0 ? -dir : dir
                quad([Vec3(p0.x, p0.y, lo), Vec3(i0.x, i0.y, lo), Vec3(i0.x, i0.y, hi), Vec3(p0.x, p0.y, hi)], Vec3(face.x, face.y, 0))
                continue
            }
            // Down to 300 below the ground (a facing, not the footing).
            let b0 = min(z0, ground(p0.x, p0.y + 20)) - 300, b1 = min(z1, ground(p1.x, p1.y + 20)) - 300
            quad([Vec3(p0.x, p0.y, b0), Vec3(p1.x, p1.y, b1), Vec3(p1.x, p1.y, z1), Vec3(p0.x, p0.y, z0)], Vec3(out.x, out.y, 0))
            quad([Vec3(p0.x, p0.y, z0), Vec3(p1.x, p1.y, z1), Vec3(i1.x, i1.y, z1), Vec3(i0.x, i0.y, z0)], .unitZ)
        }
        var plinth = Entity(name: name, content: .mesh(m))
        plinth.materials = [0: "stone-dark"]
        b.insert(plinth)
    }

    // Railings: around the stair well on the second floor, the void and the well on the loft.
    func rail(_ name: String, from a: Vec2, to bb: Vec2, z: Double, h: Double = 1000, infill: RailingSpec.Infill = .balusters, location: RailingSpec.Location = .gallery) {
        let d = bb - a
        let len = d.length
        _ = d; _ = len
        b.insert(Entity(name: name, content: .parametric(.railing(RailingSpec(path: [a, bb], baseZ: z, height: h, infill: infill, location: location,
                                                                              fallHeight: z - L1)))))
    }
    // The well's south edge east of the arriving flight, and the open core between the flights.
    // The floor edge along the well's south side, from the arriving flight's top to the east
    // wall: the only place the second floor borders the open core and the first flight. The
    // stair's own balustrade guards the flights and winders round the core.
    b.insert(Entity(name: "Rekkverk trappeåpning", content: .parametric(.railing(RailingSpec(
        path: [Vec2(9770, 6060), Vec2(7990, 6060)],   // on the floor, 40 back from the edge
        baseZ: L2, height: 1000, infill: .slatWall, location: .gallery, fallHeight: L2 - L1)))))   // oak slats with a cap, like the loft
    rail("Rekkverk opent nord", from: Vec2(250, 6100), to: Vec2(6735, 6100), z: L3, infill: .framelessGlass)   // frameless glass on the loft
    rail("Rekkverk opent øst", from: Vec2(6715, 6100), to: Vec2(6715, 1800), z: L3, infill: .framelessGlass)   // frameless glass on the loft
    rail("Rekkverk opent sør", from: Vec2(250, 1760), to: Vec2(6735, 1760), z: L3, infill: .framelessGlass)   // frameless glass on the loft
    rail("Rekkverk trapp hems", from: Vec2(9840, 250), to: Vec2(9840, stairEnd23), z: L3, infill: .slatWall)   // oak slats with a cap, like the slat wall below

    // Terraces (2000 deep, from x = 3900 to the east end), the posts carrying the roof over
    // them, and the glass railing on the upper terrace between the posts.
    b.insert(Entity(name: "Terrasse 1. etg", transform: .translation(Vec3(3900, -2000, -150)), content: .box(size: Vec3(W - 3900, 2000, 150))))
    var terrace = Entity(name: "Terrasse 2. etg", transform: .translation(Vec3(3900, -2000, L2 - 150)), content: .box(size: Vec3(W - 3900, 2000, 150)))
    terrace.materials = [0: "paint-black"]        // black deck edge (photo)
    b.insert(terrace)
    let posts = [3901.0, 7134, 10467, 13551]
    for (i, x) in posts.enumerated() {
        let top = L3 + eave - 1875 * slope           // roof underside over the post centre
        // As built (photo): slim black steel columns, 120 × 120, centred where the drawing's 250 posts are.
        var post = Entity(name: "Stolpe \(i + 1)", transform: .translation(Vec3(x + 65, -1935, -150)), content: .box(size: Vec3(120, 120, top + 150)))
        post.materials = [0: "paint-black"]
        b.insert(post)
    }
    for i in 0..<3 {
        rail("Glassrekkverk terrasse \(i + 1)", from: Vec2(posts[i] + 190, -1980), to: Vec2(posts[i + 1] + 60, -1980), z: L2, h: 1000, infill: .glass, location: .balcony)   // TEK17 § 12-15: 1.0 m (drawn 900)
    }
    // TEK17 § 12-15: the terrace's open ends need guarding too, from the corner posts to the facade.
    rail("Glassrekkverk terrasse vest", from: Vec2(posts[0] + 20, -1810), to: Vec2(posts[0] + 20, -20), z: L2, h: 1000, infill: .glass, location: .balcony)
    rail("Glassrekkverk terrasse øst", from: Vec2(posts[3] + 230, -1810), to: Vec2(posts[3] + 230, -20), z: L2, h: 1000, infill: .glass, location: .balcony)

    // Kitchen on the second floor: U-shaped along the north wall, the west wall and the end
    // wall by the stair well, with the island in the middle. Blind corner cabinets take the
    // two corners, continuous worktops with sink and hob cut-outs, splash-backs and wall
    // cabinets up to the ceiling; two ovens and an oven/microwave tower by the stair wall.
    let d = 580.0
    let northItems: [(String, CabinetSpec)] = [
        ("Hjørneskap 1180", CabinetSpec(kind: .blindCornerLeft, width: 1180)),
        ("Skuffeskap 600", CabinetSpec(kind: .drawerBase, width: 600)),
        ("Oppvaskskap 800", CabinetSpec(kind: .sinkBase, width: 800)),
        ("Oppvaskmaskin 600", CabinetSpec(kind: .dishwasher, width: 600)),
        ("Skuffeskap 800", CabinetSpec(kind: .drawerBase, width: 800)),
        ("Skuffeskap 600 ", CabinetSpec(kind: .drawerBase, width: 600)),
        ("Benkeskap 685", CabinetSpec(kind: .base, width: 685)),
        ("Hjørneskap 1180 ", CabinetSpec(kind: .blindCornerRight, width: 1180)),
    ]
    // Integrated fridge and freezer side by side by the kitchen door, opening from the middle.
    let westItems: [(String, CabinetSpec)] = [
        ("Integrert fryseskap 600", CabinetSpec(kind: .freezerTall, width: 600, doors: 1)),
        ("Integrert kjøleskap 600", CabinetSpec(kind: .fridgeTall, width: 600, doors: 1)),
        ("Skuffeskap 800", CabinetSpec(kind: .drawerBase, width: 800)),
    ]
    let eastItems: [(String, CabinetSpec)] = [
        ("Benkeskap 570", CabinetSpec(kind: .base, width: 570)),
        ("Høyskap med ovn 600", CabinetSpec(kind: .ovenTowerSingle, width: 600)),
        ("Høyskap med ovn 600 ", CabinetSpec(kind: .ovenTowerSingle, width: 600)),
    ]
    // Double-sided island, 2800 long, back to back: the kitchen side (facing the north run,
    // 600 deep) with the induction hob and its downdraft extractor centred and the built-in
    // microwave (Siemens BF523LMB1) at the west end; the living-room side (400 deep) with
    // drawers and cupboards. 1200 free in front of every cabinet (Byggforsk 361.410).
    let islandX = 2070.0, islandLen = 2800.0, islandFront = inT - d - 1220   // kitchen-side front line
    let islandKitchenItems: [(String, CabinetSpec)] = [      // east → west (fronts face north)
        ("Øyskap 600", CabinetSpec(kind: .drawerBase, width: 600, depth: 600)),
        ("Øyskap 400", CabinetSpec(kind: .drawerBase, width: 400, depth: 600)),
        ("Platetopp i øy 800", CabinetSpec(kind: .hobBase, width: 800, depth: 600, drawers: 2)),
        ("Øyskap 400 ", CabinetSpec(kind: .drawerBase, width: 400, depth: 600)),
        ("Mikro i øy 600", CabinetSpec(kind: .microwaveBase, width: 600, depth: 600)),
    ]
    let islandLivingItems: [(String, CabinetSpec)] = [       // west → east (fronts face south)
        ("Øyskap stue 600", CabinetSpec(kind: .base, width: 600, depth: 400)),
        ("Øyskap stue 800", CabinetSpec(kind: .drawerBase, width: 800, depth: 400)),
        ("Øyskap stue 800 ", CabinetSpec(kind: .drawerBase, width: 800, depth: 400)),
        ("Øyskap stue 600 ", CabinetSpec(kind: .base, width: 600, depth: 400)),
    ]
    let kitchenRuns = [
        KitchenRun(name: "Nordvegg", start: Vec2(inL, inT - d), direction: Vec2(1, 0), items: northItems,
                   wallCabinets: [800, 800, 800, 800, 800, 800, 800, 320]),   // the last 525 is the ventilation shaft (clad in oak)
        // Side runs' wall cabinets reach the north run's wall cabinets (320 deep) in the corners.
        KitchenRun(name: "Vestvegg", start: Vec2(inL + d, inT - d - 2000), direction: Vec2(0, 1), items: westItems,
                   wallCabinets: [800 + d - 320], wallFrom: 1200),
        KitchenRun(name: "Østvegg", start: Vec2(6695 - d, inT - d), direction: Vec2(0, -1), items: eastItems,
                   wallCabinets: [570 + d - 320], wallFrom: -(d - 320)),
        KitchenRun(name: "Kjøkkenøy", start: Vec2(islandX + islandLen, islandFront), direction: Vec2(-1, 0), items: islandKitchenItems, splashBack: false, backOverhang: 420),   // one top over both sides
        KitchenRun(name: "Kjøkkenøy stueside", start: Vec2(islandX - 19, islandFront - 600 - 400), direction: Vec2(1, 0), items: islandLivingItems, splashBack: false, endPanels: false, worktop: false),   // in line with the kitchen side between its end panels
    ]
    KitchenBuilder.build(name: "Kjøkken", runs: kitchenRuns, style: .scandinavianOak, z: L2, into: &b)

    // Laundry in vask/teknisk (owner): along the north wall between the water manifold
    // (X 3400–4000) and the ventilation unit by the shaft. A utility sink next to the
    // manifold, washer and dryer side by side under one worktop (650 deep for the machines
    // and their hoses; 900 to the top), wall cabinets above in the kitchen's oak. 1645 free
    // in front to the south wall. TEK17 § 13-15: the room has water installations, so a
    // floor drain, and the washer a water stop with a leak sensor (cut list).
    let laundryD = 650.0
    KitchenBuilder.build(name: "Vaskerom", runs: [
        KitchenRun(name: "Vaskebenk", start: Vec2(4050, inT - laundryD), direction: Vec2(1, 0), items: [
            ("Skyllekar 600", CabinetSpec(kind: .sinkBase, width: 600, depth: laundryD)),
            ("Vaskemaskin 600", CabinetSpec(kind: .washer, width: 600, depth: laundryD)),
            ("Tørketrommel 600", CabinetSpec(kind: .dryer, width: 600, depth: laundryD)),
        ], wallCabinets: [600, 600, 600]),
    ], style: .scandinavianOak, z: L1, into: &b)
    var drain = Entity(name: "Sluk vask/teknisk", transform: .translation(Vec3(4850, 6650, L1)), content: .box(size: Vec3(150, 150, 3)))
    drain.materials = [0: "steel"]
    b.insert(drain)

    // ---- Ventilation (balanced, heat recovery) ----
    // The unit stands in vask/teknisk in front of a shaft in its north-east corner (X 5850–6695,
    // Y 7430–7750) that rises through the kitchen's blind corner (the last wall cabinet gives
    // way to it) and the loft to the roof. Ground floor: supply and extract trunks under a
    // ceiling lowered 200 in the gang (owner's go-ahead), branches in the floor joists (2370–
    // 2670) to ceiling valves. Upper floors: a duct boxing along the loft's eaves feeds ceiling
    // valves in the second floor and wall valves in the loft. The hob's downdraft extractor
    // has its own duct: straight down through the floor into vask/teknisk, along its ceiling
    // to the shaft and up to its own roof hood. Airflows (m³/h) per TEK17 § 13-2: supply
    // 1.2 per m² overall and 26 per bed, extract at least the minimum per wet room, balanced.
    func mep(_ name: String, _ object: ParametricObject, at t: Transform = .identity) {
        b.insert(Entity(name: name, transform: t, content: .parametric(object)))
    }
    func duct(_ name: String, _ system: DuctSpec.System, _ airflow: Double, _ pts: [Vec3], diameter: Double? = nil, maxVelocity: Double = 3) {
        mep(name, .duct(DuctSpec(path: pts, diameter: diameter ?? DuctSpec.size(for: airflow, maxVelocity: maxVelocity), system: system, airflow: airflow)))
    }
    func valve(_ name: String, _ role: AirTerminalSpec.Role, _ airflow: Double, at p: Vec3, wall: Bool = false, floor: Bool = false, facing: Double = 0, linear: Bool = false) {
        var spec = AirTerminalSpec(role: role, airflow: airflow, diameter: DuctSpec.size(for: airflow), mount: floor ? .floor : (wall ? .wall : .ceiling))
        if linear { spec.linear = true }
        mep(name, .airTerminal(spec), at: .translation(p) * .rotation(angle: facing, axis: .unitZ))
    }
    let ceil1 = L2 - 300, joist = ceil1 + 100, gangDuct = ceil1 - 100, techDuct = 2050.0, hobDuct = 2290.0
    let ceil2 = L3 - 150
    func roofUnderside(_ y: Double) -> Double { L3 + eave + min(y, D - y) * slope }
    // Equipment in vask/teknisk (X 1925–6695, Y 5455–7750).
    let unitSpec = EquipmentSpec(kind: .ventilationUnit, width: 660, depth: 500, height: 1000, baseZ: 900, airflow: 360, heatRecovery: 0.85, sfp: 1.2)
    let unitX = 6100 - 660 * 0.125, unitY = 6930.0
    mep("Ventilasjonsaggregat", .equipment(unitSpec), at: .translation(Vec3(unitX, unitY, L1)))
    let portY = unitY + 250, portZ = 1900.0
    let xOut = 6100.0, xExh = 6265.0, xSup = 6430.0, xExt = 6595.0, xHob = 6265.0, yShaft = 7590.0   // hob, supply, extract rise; outdoor and exhaust go west
    mep("Varmtvannsbereder 200 L", .equipment(EquipmentSpec(kind: .waterHeater, width: 600, depth: 600, height: 1550, volume: 200)), at: .translation(Vec3(2000, 7100, L1)))
    mep("Trykktank", .equipment(EquipmentSpec(kind: .pressureTank, width: 400, depth: 400, height: 750, volume: 60)), at: .translation(Vec3(2700, 7300, L1)))
    mep("Vanninntak", .equipment(EquipmentSpec(kind: .waterInlet, width: 50, depth: 50, height: 1000)), at: .translation(Vec3(3275, 7675, L1)))
    mep("Fordelerskap rør-i-rør", .equipment(EquipmentSpec(kind: .manifold, width: 600, depth: 110, height: 600, baseZ: 1000)), at: .translation(Vec3(3400, 7640, L1)))
    mep("Sikringsskap", .equipment(EquipmentSpec(kind: .electricalPanel, width: 600, depth: 150, height: 900, baseZ: 1100)),
        at: .translation(Vec3(2700, 5605, L1)) * .rotation(angle: .pi, axis: .unitZ))
    // The shaft: boxed on each floor (on the second floor above the worktop, clad like the
    // wall cabinets beside it), and in the loft up to the roof.
    // Three risers (hob, supply, extract at X 6265/6430/6595, Y 7590) in a 525 × 260 shaft
    // tight in the corner; the loft's valves sit on its faces and only the hob duct goes on up.
    for (name, x0, z0, z1) in [("Teknisk sjakt 1. etg", 6170.0, L1, ceil1), ("Teknisk sjakt 2. etg", 6170, L2 + 900, ceil2), ("Teknisk sjakt hems", 6170, L3, roofUnderside(7490))] {
        let x1 = 6695.0
        var shaft = Entity(name: name, transform: .translation(Vec3(x0, 7490, z0)), content: .box(size: Vec3(x1 - x0, 7750 - 7490, z1 - z0)))
        shaft.materials = [0: name.hasSuffix("2. etg") ? "front-oak" : "plaster-white"]
        b.insert(shaft)
    }
    // Ceiling lowered 200 in the ground-floor gang for the trunks.
    var gangCeiling = Entity(name: "Nedforet himling gang", transform: .translation(Vec3(1925, 4050, ceil1 - 220)), content: .box(size: Vec3(10800 - 1925, 5355 - 4050, 20)))
    gangCeiling.materials = [0: "plaster-white"]
    b.insert(gangCeiling)
    // Its north edge is open between the stair wall (X 6745) and the bath wall (X 10800), where
    // the gang widens towards the stair: closed with a side panel down to the lowered ceiling.
    // The storeroom east of it (X 10900–13550, Y 4050–5650) is lowered too (owner), hiding the
    // ducts to the future bedroom and the bath.
    var bodCeiling = Entity(name: "Nedforet himling bod", transform: .translation(Vec3(10900, 4050, ceil1 - 220)), content: .box(size: Vec3(inR - 10900, 5650 - 4050, 20)))
    bodCeiling.materials = [0: "plaster-white"]
    b.insert(bodCeiling)
    var gangSkirt = Entity(name: "Nedforing side gang", transform: .translation(Vec3(6745, 5335, ceil1 - 220)), content: .box(size: Vec3(10800 - 6745, 20, 220)))
    gangSkirt.materials = [0: "plaster-white"]
    b.insert(gangSkirt)
    // Unit connections (owner: through a side wall via the boxed hallway, not the roof):
    // outdoor air and exhaust run under the lowered gang and entry ceilings to grilles on the
    // west gable, about 1 m apart (exhaust to the south of the intake); both insulated.
    let roofTop = roofUnderside(yShaft) + 300
    duct("Uteluft", .outdoor, 360, [Vec3(xOut, portY, portZ), Vec3(xOut, portY, techDuct), Vec3(xOut, 5560, techDuct), Vec3(xOut, 5560, gangDuct),
                                     Vec3(xOut, 5260, gangDuct), Vec3(-5, 5260, gangDuct)], diameter: 160)
    duct("Avkast", .exhaust, 360, [Vec3(xExh, portY, portZ), Vec3(xExh, portY, techDuct), Vec3(xExh, 5560, techDuct), Vec3(xExh, 5560, gangDuct),
                                    Vec3(xExh, 5080, gangDuct), Vec3(600, 5080, gangDuct), Vec3(600, 4200, gangDuct), Vec3(-5, 4200, gangDuct)], diameter: 160)
    for (name, y) in [("Rist uteluft", 5260.0), ("Rist avkast", 4200)] {
        mep(name, .airTerminal(AirTerminalSpec(role: name.hasSuffix("uteluft") ? .supply : .extract, airflow: 0, diameter: 160, mount: .wall, exterior: true)),
            at: .translation(Vec3(-20, y, gangDuct)) * .rotation(angle: -.pi / 2, axis: .unitZ))   // on the brick face
    }
    var entryCeiling = Entity(name: "Nedforet himling entré", transform: .translation(Vec3(inL, 4050, ceil1 - 220)), content: .box(size: Vec3(1825 - inL, 5355 - 4050, 20)))
    entryCeiling.materials = [0: "plaster-white"]
    b.insert(entryCeiling)
    duct("Kjøkkenavtrekk platetopp", .kitchenHood, 400, [Vec3(3470, 5650, L2 + 200), Vec3(3470, 5650, hobDuct), Vec3(3470, 7300, hobDuct), Vec3(xHob, 7300, hobDuct), Vec3(xHob, yShaft, hobDuct), Vec3(xHob, yShaft, roofTop + 100)], diameter: 150)
    for (name, x) in [("Takhatt kjøkkenavtrekk", xHob)] {
        mep(name, .equipment(EquipmentSpec(kind: .roofHood, width: 200, depth: 200, height: 500)), at: .translation(Vec3(x - 100, yShaft - 100, roofTop - 100)))
    }

    // Ground floor (owner: valves in the side walls, no lowered ceilings in the rooms). The
    // gang box carries four lines: supply (Y 4300), extract (4650), exhaust (5080) and outdoor
    // air (5260). Bedrooms and the living room get supply valves high in the corridor wall;
    // the future bedroom and the bath are served through the storeroom (ducts exposed there);
    // vask/teknisk has a valve on the extract main; only the WC's extract runs in the joists.
    duct("Tilluft hovedkanal 1. etg", .supply, 320, [Vec3(xSup, portY, portZ), Vec3(xSup, portY, techDuct), Vec3(xSup, 5560, techDuct), Vec3(xSup, 5560, joist),
                                                     Vec3(xSup, 4300, joist), Vec3(xSup, 4300, gangDuct)])
    duct("Avtrekk hovedkanal 1. etg", .extract, 275, [Vec3(xExt, portY, portZ), Vec3(xExt, portY, techDuct), Vec3(xExt, 5560, techDuct), Vec3(xExt, 5560, gangDuct), Vec3(xExt, 4650, gangDuct)])
    valve("Avtrekksventil vask / teknisk", .extract, 50, at: Vec3(xExt, 6200, techDuct - 80))
    duct("Tilluft gang vest", .supply, 80, [Vec3(xSup, 4300, gangDuct), Vec3(3300, 4300, gangDuct)])
    duct("Tilluft gang øst", .supply, 150, [Vec3(xSup, 4300, gangDuct), Vec3(10500, 4300, gangDuct), Vec3(11800, 4300, gangDuct), Vec3(11800, 3950, gangDuct)])
    duct("Avtrekk gang vest", .extract, 60, [Vec3(xExt, 4650, gangDuct), Vec3(2200, 4650, gangDuct)])
    duct("Avtrekk gang øst", .extract, 165, [Vec3(xExt, 4650, gangDuct), Vec3(12200, 4650, gangDuct), Vec3(12200, 5750, gangDuct)])
    func wallSupply(_ name: String, x: Double, _ q: Double) {
        if x != 11800 { duct("Tilluft \(name)", .supply, q, [Vec3(x, 4300, gangDuct), Vec3(x, 3950, gangDuct)]) }
        valve("Tilluftsventil \(name)", .supply, q, at: Vec3(x, 3945, gangDuct), wall: true)   // on the room side of the wall face
    }
    wallSupply("sov 1", x: 3300, 40)
    wallSupply("sov 2", x: 5700, 40)
    wallSupply("stue", x: 7700, 55)
    wallSupply("fremt. sov", x: 11800, 40)
    valve("Avtrekksventil bad", .extract, 75, at: Vec3(12200, 5755, gangDuct), wall: true, facing: .pi)
    duct("Avtrekk bod", .extract, 20, [Vec3(11500, 4650, gangDuct), Vec3(11500, 4650, ceil1 - 200)])
    valve("Avtrekksventil bod", .extract, 20, at: Vec3(11500, 4650, ceil1 - 200))   // in the lowered ceiling
    duct("Avtrekk dusj / WC", .extract, 60, [Vec3(2200, 4650, gangDuct), Vec3(2200, 4650, joist), Vec3(1000, 4650, joist), Vec3(1000, 7300, joist), Vec3(1000, 7300, ceil1)])
    valve("Avtrekksventil dusj / WC", .extract, 60, at: Vec3(1000, 7300, ceil1))

    // Second floor and loft, without boxing (owner: no duct box round the loft). The loft
    // floor is only 150 thick and the second floor has no lowered ceilings, so the second
    // floor is fed from below, through the 300 deck over the ground floor (joist zone 2370–
    // 2670): linear floor grilles in front of the glazing in the living room and the bedroom
    // (the supply washes the cold glass), and the bath's extract up a boxed corner by the
    // WC. The loft's valves sit on the shaft, which now runs from the loft floor to the roof.
    // Kitchen / living room: off the ground-floor supply main in the joists (Y 4450, south
    // of the WC's extract), one grille along the west glass and one along the south glass.
    duct("Tilluft 2. etg stue", .supply, 90, [Vec3(xSup, 4450, joist), Vec3(2400, 4450, joist), Vec3(400, 4450, joist), Vec3(400, 2800, joist), Vec3(400, 2800, L2 - 30)])
    valve("Tilluftsventil kjøkken / stue vest", .supply, 45, at: Vec3(400, 2800, L2), floor: true, facing: .pi / 2)
    duct("Tilluft 2. etg stue sør", .supply, 45, [Vec3(2400, 4450, joist), Vec3(2400, 420, joist), Vec3(2400, 420, L2 - 30)])
    valve("Tilluftsventil kjøkken / stue sør", .supply, 45, at: Vec3(2400, 420, L2), floor: true)
    // Bedroom: from the gang's supply in the storeroom's lowered ceiling, up into the joists
    // and a grille in front of the east window.
    duct("Tilluft sov 2. etg", .supply, 55, [Vec3(11800, 4300, gangDuct), Vec3(13300, 4300, gangDuct), Vec3(13300, 4300, joist), Vec3(13300, 4700, joist), Vec3(13300, 4700, L2 - 30)])
    valve("Tilluftsventil sov 2. etg", .supply, 55, at: Vec3(13300, 4700, L2), floor: true, facing: .pi / 2)
    // Bath: extract from the gang's extract up through the joists into a 200 × 200 boxed
    // corner beside the WC (X 9900–10100, Y 250–450), the valve high on the box.
    duct("Avtrekk bad 2. etg", .extract, 70, [Vec3(10000, 4650, gangDuct), Vec3(10000, 4650, joist), Vec3(10000, 350, joist), Vec3(10000, 350, ceil2 - 150)])
    valve("Avtrekksventil bad 2. etg", .extract, 70, at: Vec3(10000, 455, ceil2 - 150), wall: true, facing: .pi)
    var bathBox = Entity(name: "Kanalkasse bad 2. etg", transform: .translation(Vec3(9900, 250, L2)), content: .box(size: Vec3(200, 200, ceil2 - L2)))
    bathBox.materials = [0: "plaster-white"]
    b.insert(bathBox)
    // Kitchen extract on the shaft's face (second floor), as before.
    duct("Tilluft stigekanal", .supply, 40, [Vec3(xSup, portY, techDuct), Vec3(xSup, yShaft, techDuct), Vec3(xSup, yShaft, L3 + 1150)])
    duct("Avtrekk stigekanal", .extract, 85, [Vec3(xExt, portY, techDuct), Vec3(xExt, yShaft, techDuct), Vec3(xExt, yShaft, L3 + 500)])
    duct("Avtrekk kjøkken", .extract, 60, [Vec3(xExt, yShaft, ceil2 - 170), Vec3(xExt, 7490, ceil2 - 170)])
    valve("Avtrekksventil kjøkken", .extract, 60, at: Vec3(xExt, 7485, ceil2 - 170), wall: true)
    // Loft (open, the TV room at its east end): a long-throw supply on the shaft's east face
    // blowing along the loft, the extract low on its south face.
    duct("Tilluft TV-stue", .supply, 40, [Vec3(xSup, yShaft, L3 + 1150), Vec3(6700, yShaft, L3 + 1150)])
    valve("Tilluftsventil TV-stue", .supply, 40, at: Vec3(6700, 7620, L3 + 1150), wall: true, facing: .pi / 2)
    duct("Avtrekk TV-stue", .extract, 25, [Vec3(xExt, yShaft, L3 + 500), Vec3(xExt, 7485, L3 + 500)])
    valve("Avtrekksventil TV-stue", .extract, 25, at: Vec3(xExt, 7485, L3 + 500), wall: true)

    // ---- Furnishing and lighting ----
    // Furniture, soft furnishings and portable lamps sit on the "Møblering" tag so they can be
    // hidden together. Ground floor beds and the stue's sofa group follow the architect's plan
    // 1; elsewhere a plain Scandinavian layout. Fixed fittings (downlights, pendants, ceiling
    // lights) belong to the building and stay untagged.
    let furnTag = Tag(name: "Møblering")
    /// Places an object by a point on its local frame (`anchor`, e.g. the middle of its back)
    /// with its front (local −y) turned towards `facing`.
    func place(_ name: String, _ object: ParametricObject, anchor: Vec2, at c: Vec2, facing f: Vec2, z: Double,
               tagged: Bool = true, materials: [Int: String] = [:]) {
        let angle = atan2(f.x, -f.y)
        let ra = Vec2(anchor.x * cos(angle) - anchor.y * sin(angle), anchor.x * sin(angle) + anchor.y * cos(angle))
        let o = c - ra
        var e = Entity(name: name, transform: .translation(Vec3(o.x, o.y, z)) * .rotation(angle: angle, axis: .unitZ), content: .parametric(object))
        if tagged { e.tag = furnTag.id }
        e.materials = materials
        b.insert(e)
    }
    /// Against a wall: `back` is the middle of the piece's back on the wall face.
    func furnish(_ name: String, _ kind: FurnitureSpec.Kind, back: Vec2, facing f: Vec2, z: Double,
                 width: Double? = nil, depth: Double? = nil, height: Double? = nil, materials: [Int: String] = [:]) {
        let s = FurnitureSpec(kind: kind, width: width, depth: depth, height: height)
        place(name, .furniture(s), anchor: Vec2(s.width / 2, s.depth), at: back, facing: f, z: z, materials: materials)
    }
    /// Free-standing: `centre` is the middle of its footprint.
    func furnishAt(_ name: String, _ kind: FurnitureSpec.Kind, centre: Vec2, facing f: Vec2, z: Double,
                   width: Double? = nil, depth: Double? = nil, height: Double? = nil, materials: [Int: String] = [:]) {
        let s = FurnitureSpec(kind: kind, width: width, depth: depth, height: height)
        place(name, .furniture(s), anchor: Vec2(s.width / 2, s.depth / 2), at: centre, facing: f, z: z, materials: materials)
    }
    /// A curtain on a window: `centre` on the wall face, hung from a track at `top`.
    func curtain(_ name: String, centre: Vec2, facing f: Vec2, width: Double, z: Double, top: Double) {
        furnish(name, .curtain, back: centre, facing: f, z: z, width: width, height: top - z)
    }
    /// A light: ceiling fittings at the ceiling point, lamps on the floor or a table top.
    func light(_ name: String, _ spec: LightSpec, at p: Vec3, materials: [Int: String] = [:]) {
        place(name, .light(spec), anchor: .zero, at: p.xy, facing: Vec2(0, -1), z: p.z, tagged: spec.kind.isPortable, materials: materials)
    }
    func downlights(_ name: String, _ pts: [Vec2], z: Double, lumens: Double = 600) {
        for (i, p) in pts.enumerated() { light("\(name) \(i + 1)", LightSpec(kind: .downlight, lumens: lumens), at: Vec3(p.x, p.y, z)) }
    }
    /// Roof underside above the loft floor at `y` (the slat ceiling hangs 40 below it).
    func loftCeiling(_ y: Double) -> Double { L3 + roofZ(y) - 40 }
    let c2 = L3 - 150                                   // second-floor ceiling under the loft floor
    let south = Vec2(0, -1), north = Vec2(0, 1), east = Vec2(1, 0), west = Vec2(-1, 0)

    // 1. etasje. Sov 1 (X 1925–4650): bed on the west wall, head north (plan 1); desk east of
    // the window.
    furnish("Seng sov 1", .bed, back: Vec2(2375, 3950), facing: south, z: L1, width: 900, depth: 2000, materials: [1: "textile-sand"])
    furnish("Nattbord sov 1", .nightstand, back: Vec2(3075, 3950), facing: south, z: L1)
    furnish("Skrivebord sov 1", .desk, back: Vec2(3900, 250), facing: north, z: L1, width: 1200, depth: 600)
    furnish("Stol sov 1", .diningChair, back: Vec2(3900, 1220), facing: south, z: L1, materials: [1: "textile-grey"])
    furnishAt("Teppe sov 1", .rug, centre: Vec2(3350, 1900), facing: south, z: L1, width: 1700, depth: 1200)
    curtain("Gardin sov 1", centre: Vec2(2801, 250), facing: north, width: 1300, z: L1 + 10, top: ceil1)
    light("Taklampe sov 1", LightSpec(kind: .ceiling, diameter: 350), at: Vec3(3290, 2100, ceil1))
    // Sov 2 (X 4750–7250): bed on the west wall, head south, nightstand by the head (plan 1).
    furnish("Seng sov 2", .bed, back: Vec2(5200, 250), facing: north, z: L1, width: 900, depth: 2000, materials: [1: "textile-sand"])
    furnish("Nattbord sov 2", .nightstand, back: Vec2(5855, 250), facing: north, z: L1, width: 400)
    furnishAt("Teppe sov 2", .rug, centre: Vec2(6250, 2500), facing: south, z: L1, width: 1600, depth: 1100)
    curtain("Gardin sov 2", centre: Vec2(6531, 250), facing: north, width: 940, z: L1 + 10, top: ceil1)
    light("Taklampe sov 2", LightSpec(kind: .ceiling, diameter: 350), at: Vec3(6000, 2100, ceil1))
    // Stue (X 7350–10980): sofa on the west wall facing east, coffee table, TV on the east wall
    // (plan 1); a reading lamp at the sofa's north end, a side table and lamp at its south end.
    furnish("Sofa stue 1. etg", .sofa, back: Vec2(7350, 2100), facing: east, z: L1, materials: [1: "textile-grey", 4: "textile-rust"])
    furnishAt("Sofabord stue 1. etg", .coffeeTable, centre: Vec2(8950, 2100), facing: east, z: L1)
    furnishAt("Teppe stue 1. etg", .rug, centre: Vec2(8900, 2100), facing: east, z: L1, width: 2400, depth: 1700)
    furnish("TV-benk stue 1. etg", .tvBench, back: Vec2(10980, 2100), facing: west, z: L1)
    furnish("TV stue 1. etg", .tv, back: Vec2(10980, 2100), facing: west, z: L1 + 800)
    furnishAt("Sidebord stue 1. etg", .sideTable, centre: Vec2(7650, 700), facing: east, z: L1)
    light("Bordlampe stue 1. etg", LightSpec(kind: .tableLamp, diameter: 280, drop: 480), at: Vec3(7650, 700, L1 + 500))
    light("Gulvlampe stue 1. etg", LightSpec(kind: .floorLamp, diameter: 420), at: Vec3(7650, 3500, L1))
    curtain("Gardin stue 1. etg", centre: Vec2(8300, 250), facing: north, width: 1400, z: L1 + 10, top: ceil1)
    downlights("Downlight stue 1. etg", [Vec2(8400, 1200), Vec2(10000, 1200), Vec2(8400, 3000), Vec2(10000, 3000)], z: ceil1)
    // Framtidig sov: a ceiling light and a curtain until it is walled off.
    curtain("Gardin fremt. sov", centre: Vec2(11731, 250), facing: north, width: 1300, z: L1 + 10, top: ceil1)
    light("Taklampe fremt. sov", LightSpec(kind: .ceiling, diameter: 350), at: Vec3(12300, 2100, ceil1))
    // Halls and wet rooms.
    light("Taklampe ytter gang", LightSpec(kind: .ceiling, diameter: 300), at: Vec3(1050, 2100, ceil1))
    light("Taklampe entré", LightSpec(kind: .ceiling, diameter: 300), at: Vec3(1050, 4700, ceil1))
    downlights("Downlight gang", [Vec2(2800, 4700), Vec2(4400, 4700), Vec2(6000, 4700), Vec2(7600, 4700), Vec2(9200, 4700), Vec2(10400, 4700)], z: ceil1 - 220)
    downlights("Downlight vask/tek", [Vec2(3000, 6600), Vec2(5000, 6600)], z: ceil1)
    downlights("Downlight dusj/WC", [Vec2(1040, 6100), Vec2(1040, 7300)], z: ceil1)
    downlights("Downlight bad 1. etg", [Vec2(12200, 6300), Vec2(12200, 7250)], z: ceil1)

    // 2. etasje. A round wood stove on the dining table's axis (Y 2600, owner), at the void's
    // east edge so its black flue rises straight to the roof: the insulated chimney clears the
    // loft floor's edge (X 6695) by 130, the column 1.35 m north is well clear, and the
    // hearth's front edge is 1.2 m from the table's end. The outlet is 1 m above the roof
    // surface. (Clearances follow common practice; the chosen stove's installation manual
    // governs.)
    let stove = Vec2(6450, 2600)
    let roofTopAtStove = L3 + roofZ(stove.y) + 250 / cos(atan(slope))
    place("Peisovn", .fireplace(FireplaceSpec(insulatedFrom: loftCeiling(stove.y) - 600 - L2, flueTop: roofTopAtStove + 1000 - L2)),
          anchor: .zero, at: stove, facing: west, z: L2, tagged: false)   // door square to the room, facing the table
    // No sofa upstairs (owner): a 3 m dining table for ten in the middle of the void, between
    // the island and the stove (the east end left free, a metre from the stove). Three pendants on long cords, 750 above the table.
    let dine = Vec2(3200, 2600)
    furnishAt("Spisebord", .diningTable, centre: dine, facing: south, z: L2, width: 3000, depth: 1000)
    // The chairs are Plan Chairs (Fredericia), imported by the build script from the model
    // library download: four a side and one at the west end.
    for (i, x) in [-1000.0, 0, 1000].enumerated() {
        let ceiling = loftCeiling(dine.y)
        light("Pendel spisebord \(i + 1)", LightSpec(kind: .pendant, diameter: 400, drop: ceiling - (L2 + 1500), lumens: 1200),
              at: Vec3(dine.x + x, dine.y, ceiling), materials: [3: "paint-black"])
    }
    // A reading corner in the south-west glass: an armchair turned to the room and the stove,
    // a floor lamp beside it. (No plant by the island: it stood in the way into the kitchen, owner.)
    furnish("Lenestol stue 2. etg", .armchair, back: Vec2(800, 800), facing: Vec2(0.7, 0.7), z: L2, materials: [1: "leather-cognac"])
    // The reading lamp is the Tripod lamp (Lombok), imported by the build script; this is its
    // light, from the shade 1.5 m up, with no fitting of its own.
    light("Gulvlampe stue 2. etg", LightSpec(kind: .floorLamp, diameter: 420, drop: 1499, fixtureHidden: true), at: Vec3(560, 1600, L2))
    // Three opal globes over the island (its middle at X 3470, Y 5430), 1650 above the floor.
    for (i, x) in [2700.0, 3470, 4240].enumerated() {
        let ceiling = loftCeiling(5430)
        light("Pendel kjøkkenøy \(i + 1)", LightSpec(kind: .globe, diameter: 250, drop: ceiling - (L2 + 1650), lumens: 800), at: Vec3(x, 5430, ceiling))
    }
    downlights("Downlight kjøkken", [Vec2(800, 7000), Vec2(2000, 7000), Vec2(3200, 7000), Vec2(4400, 7000), Vec2(5600, 7000), Vec2(550, 6400)], z: c2)
    downlights("Downlight trapperom 2. etg", [Vec2(8300, 5000), Vec2(7400, 4400)], z: c2)
    // Sov (X 9900–13550, Y 4055–7750): double bed against the north wall (plan 2), nightstands
    // with lamps, a rug at the foot, a curtain on the east window.
    furnish("Seng sov 2. etg", .bed, back: Vec2(12150, 7750), facing: south, z: L2, width: 1800, depth: 2100, materials: [1: "textile-grey"])
    furnish("Nattbord sov 2. etg vest", .nightstand, back: Vec2(11005, 7750), facing: south, z: L2)
    furnish("Nattbord sov 2. etg øst", .nightstand, back: Vec2(13295, 7750), facing: south, z: L2)
    light("Nattbordlampe vest", LightSpec(kind: .tableLamp, diameter: 260, drop: 420, lumens: 400), at: Vec3(11005, 7550, L2 + 450))
    light("Nattbordlampe øst", LightSpec(kind: .tableLamp, diameter: 260, drop: 420, lumens: 400), at: Vec3(13295, 7550, L2 + 450))
    furnishAt("Teppe sov 2. etg", .rug, centre: Vec2(12150, 5250), facing: south, z: L2, width: 2400, depth: 1600)
    curtain("Gardin sov 2. etg", centre: Vec2(inR, 4550), facing: west, width: 1300, z: L2 + 10, top: c2)
    light("Taklampe sov 2. etg", LightSpec(kind: .ceiling, diameter: 400), at: Vec3(11700, 5900, c2))
    downlights("Downlight bad 2. etg", [Vec2(10700, 1100), Vec2(10700, 2900), Vec2(12750, 850)], z: c2)
    downlights("Downlight garderobe", [Vec2(12750, 2750)], z: c2)

    // 3. etasje (TV-stue): sofa under the ridge facing a TV bench to the south, coffee table,
    // rug, an armchair by the stair rail, a reading lamp and a globe over the sitting area.
    furnish("Sofa TV-stue", .sofa, back: Vec2(11700, 6300), facing: south, z: L3, width: 2600, materials: [1: "textile-olive", 4: "textile-sand"])
    furnishAt("Sofabord TV-stue", .coffeeTable, centre: Vec2(11700, 4700), facing: south, z: L3)
    furnishAt("Teppe TV-stue", .rug, centre: Vec2(11700, 4600), facing: south, z: L3, width: 3000, depth: 2000)
    furnish("TV-benk TV-stue", .tvBench, back: Vec2(11700, 2700), facing: north, z: L3)
    furnish("TV TV-stue", .tv, back: Vec2(11700, 2780), facing: north, z: L3 + 470)
    furnish("Lenestol TV-stue", .armchair, back: Vec2(9950, 4700), facing: east, z: L3, materials: [1: "textile-sand"])
    light("Gulvlampe TV-stue", LightSpec(kind: .floorLamp, diameter: 420), at: Vec3(10300, 6200, L3))
    furnishAt("Plante TV-stue", .plant, centre: Vec2(13150, 6100), facing: south, z: L3, width: 500, depth: 500, height: 1300)
    light("Pendel TV-stue", LightSpec(kind: .globe, diameter: 400, drop: loftCeiling(4300) - (L3 + 2100), lumens: 1500), at: Vec3(11700, 4300, loftCeiling(4300)))

    // ---- Electrical: lighting circuits ----
    // From the panel in vask/teknisk (its top at X 2400, Y 5530, Z 2000). Ground floor: up into
    // the floor joists over the ceiling (Z 2430). Second floor: on through the technical shaft
    // (X 6600, Y 7650) into the loft floor's joists (Z 5030). Roof circuit: up the shaft to the
    // cavity under the sloping ceiling, along the ridge and down the slopes to the pendants in
    // the void and the loft. Switches by the doors at 1050, on the latch side where known.
    func fittings(_ prefix: String) -> [EntityID] {
        b.model.allEntities.filter { $0.name.hasPrefix(prefix) && $0.content.light != nil }.map(\.id)
    }
    let panelTop = Vec3(2400, 5530, L1 + 2000)
    let z1 = ceil1 + 60, z2 = L3 - 90
    let zone1: (Vec2) -> Double = { _ in z1 }
    let zone2: (Vec2) -> Double = { _ in z2 }
    let roofZone: (Vec2) -> Double = { p in L3 + roofZ(p.y) - 20 }
    let shaft = Vec2(6600, 7650)
    let sw1 = L1 + 1050, sw2 = L2 + 1050, sw3 = L3 + 1050
    let landing = Vec3(6795, 5450, sw2)                 // kitchen end wall, facing the stair landing
    typealias G = ElectricalPlanner.Group
    /// A wall's door opening, by the wall's name and the door's index among its openings: the
    /// switch goes on its handle side.
    func door(_ wall: String, _ index: Int) -> (wall: EntityID, opening: Int)? {
        b.model.allEntities.first { $0.name == wall && $0.content.wall != nil }.map { ($0.id, index) }
    }
    let circuits: [ElectricalPlanner.Circuit] = [
        .init(name: "Kurs 1 Lys 1. etg", riser: [panelTop, Vec3(panelTop.x, panelTop.y, z1)], groups: [
            G(name: "Vask/teknisk", lights: fittings("Downlight vask/tek"), switchAt: .zero, switchFacing: north, zone: zone1, door: door("Innervegg vask/tek", 1)),
            G(name: "Dusj/WC", lights: fittings("Downlight dusj/WC"), switchAt: .zero, switchFacing: north, zone: zone1, door: door("Innervegg vask/tek", 0)),
            G(name: "Entré", lights: fittings("Taklampe entré"), switchAt: .zero, switchFacing: west, zone: zone1, door: door("Innervegg gang 1. etg", 0)),
            G(name: "Ytter gang", lights: fittings("Taklampe ytter gang"), switchAt: .zero, switchFacing: south, zone: zone1, door: door("Innervegg gang 1. etg", 0)),
            G(name: "Gang", lights: fittings("Downlight gang"), switchAt: .zero, switchFacing: east, zone: zone1, door: door("Vegg entré/gang", 0)),
            G(name: "Sov 1", lights: fittings("Taklampe sov 1"), switchAt: .zero, switchFacing: south, zone: zone1, door: door("Innervegg gang 1. etg", 1)),
            G(name: "Sov 2", lights: fittings("Taklampe sov 2"), switchAt: .zero, switchFacing: south, zone: zone1, door: door("Innervegg gang 1. etg", 2)),
            G(name: "Stue", lights: fittings("Downlight stue 1. etg"), switchAt: .zero, switchFacing: south, zone: zone1, dimmer: true, door: door("Innervegg gang 1. etg", 3)),
            G(name: "Fremt. sov", lights: fittings("Taklampe fremt. sov"), switchAt: .zero, switchFacing: east, zone: zone1, door: door("Vegg stue/fremt. sov", 0)),
            G(name: "Bad 1. etg", lights: fittings("Downlight bad 1. etg"), switchAt: .zero, switchFacing: east, zone: zone1, door: door("Badvegg 1. etg", 1)),
        ]),
        .init(name: "Kurs 2 Lys 2. etg", riser: [panelTop, Vec3(panelTop.x, panelTop.y, z1), Vec3(shaft.x, panelTop.y, z1), Vec3(shaft.x, shaft.y, z1), Vec3(shaft.x, shaft.y, z2)], groups: [
            G(name: "Kjøkken", lights: fittings("Downlight kjøkken"), switchAt: landing, switchFacing: east, zone: zone2),
            G(name: "Trapperom", lights: fittings("Downlight trapperom"), switchAt: landing, switchFacing: east, zone: zone2),
            G(name: "Sov 2. etg", lights: fittings("Taklampe sov 2. etg"), switchAt: .zero, switchFacing: east, zone: zone2, door: door("Innervegg trapp/sov 2. etg", 0)),
            G(name: "Bad 2. etg", lights: fittings("Downlight bad 2. etg"), switchAt: .zero, switchFacing: south, zone: zone2, door: door("Innervegg sov 2. etg", 0)),
            G(name: "Garderobe", lights: fittings("Downlight garderobe"), switchAt: .zero, switchFacing: south, zone: zone2, door: door("Innervegg sov 2. etg", 1)),
        ]),
        .init(name: "Kurs 3 Lys tak og hems", riser: [panelTop, Vec3(panelTop.x, panelTop.y, z1), Vec3(shaft.x, panelTop.y, z1), Vec3(shaft.x, shaft.y, z1), Vec3(shaft.x, shaft.y, roofZone(shaft))], groups: [
            G(name: "Spisebord", lights: fittings("Pendel spisebord"), switchAt: landing, switchFacing: east, zone: roofZone, via: [Vec2(shaft.x, 3850)], dimmer: true),
            G(name: "Kjøkkenøy", lights: fittings("Pendel kjøkkenøy"), switchAt: landing, switchFacing: east, zone: roofZone, via: [Vec2(4300, 3850)], dimmer: true),
            G(name: "TV-stue", lights: fittings("Pendel TV-stue"), switchAt: Vec3(inR, 5600, sw3), switchFacing: west, zone: roofZone, via: [Vec2(4300, 3850), Vec2(11700, 3850)], dimmer: true),
        ]),
    ]
    ElectricalPlanner.build(circuits, into: &b)

    b.modifySettings { s in
        s.tags = [furnTag]
        s.levels = [
            Level(name: "1. etasje", elevation: L1, height: L2 - L1),
            Level(name: "2. etasje", elevation: L2, height: L3 - L2),
            Level(name: "3. etasje (hems)", elevation: L3, height: ridge),
        ]
        s.rooms = [
            RoomAnnotation(anchor: Vec2(1000, 2000), z: L1, name: "Ytter gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(3300, 2000), z: L1, name: "Sov 1", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(6000, 2000), z: L1, name: "Sov 2", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(9000, 2000), z: L1, name: "Stue", usage: .oppholdsrom),
            RoomAnnotation(anchor: Vec2(12300, 2000), z: L1, name: "Fremt. sov", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(1000, 4700), z: L1, name: "Entré", usage: .gang),
            RoomAnnotation(anchor: Vec2(1000, 6200), z: L1, name: "Dusj / WC", usage: .bad),
            RoomAnnotation(anchor: Vec2(5000, 4700), z: L1, name: "Gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(3500, 6500), z: L1, name: "Vask / teknisk", usage: .vaskerom),
            RoomAnnotation(anchor: Vec2(12200, 6800), z: L1, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(12200, 4800), z: L1, name: "Bod", usage: .bod),
            RoomAnnotation(anchor: Vec2(4000, 4000), z: L2, name: "Kjøkken / stue", usage: .kjokken),
            RoomAnnotation(anchor: Vec2(11700, 6000), z: L2, name: "Sov", usage: .soverom, beds: 2),
            RoomAnnotation(anchor: Vec2(10800, 2000), z: L2, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(12700, 2700), z: L2, name: "Garderobe", usage: .bod),
            RoomAnnotation(anchor: Vec2(10000, 5000), z: L3, name: "TV-stue", usage: .oppholdsrom),
            RoomAnnotation(anchor: Vec2(9350, 3000), z: L2, name: "Bod under trapp", usage: .trappebod),
        ]
    }
    // As built: the cladding runs past the floor edges and the eaves are dark.
    for e in b.model.allEntities {
        if e.name.hasPrefix("Dekke 2") || e.name.hasPrefix("Dekke 3") { b.setMaterial(e.id, slot: 2, "dobbelfals-brun") }
        if e.name == "Tak" { b.setMaterial(e.id, slot: 1, "paint-black"); b.setMaterial(e.id, slot: 3, "trim-brown") }   // black soffits (as built)
    }
    // Stairs leave out balusters where walls and the shelves already guard their sides.
    StairGuards.update(&b)
    model = b.model
    return model
}

/// Rim top of the Bathlife Ideal 1530 along its length (u = 0 head … 1 foot), mm above the floor.
func tubRimTop(_ u: Double) -> Double { smoothInterp(u, [(0, 760), (0.12, 745), (0.35, 690), (0.6, 680), (1, 700)]) }

/// Piecewise cosine interpolation through (u, value) keys.
func smoothInterp(_ u: Double, _ keys: [(Double, Double)]) -> Double {
    guard let i = keys.lastIndex(where: { $0.0 <= u }), i + 1 < keys.count else { return u <= keys[0].0 ? keys[0].1 : keys.last!.1 }
    let (u0, v0) = keys[i], (u1, v1) = keys[i + 1]
    let t = (1 - cos(Double.pi * (u - u0) / (u1 - u0))) / 2
    return v0 + (v1 - v0) * t
}

/// A slipper tub with a roll-top rim after Bathlife Ideal 1530's drawing, for previews: one
/// lofted skin from the outside bottom, up and over the roll and down the inside. Head at x = 0,
/// centred on y = 0. Slot 0 acrylic, slot 1 the feet.
func rollTopTub() -> TriMesh {
    let L = 1530.0, n = 120, R = 28.0
    func halfWidth(_ u: Double) -> Double { smoothInterp(u, [(0, 335), (0.18, 335), (0.55, 300), (0.85, 310), (1, 310)]) }
    // A ring: the plan outline inset by `o`, scaled about the centre by (sx, sy), its height from `z(u)`.
    func ring(_ o: Double, sx: Double = 1, sy: Double = 1, _ z: (Double) -> Double) -> [Vec3] {
        (0..<n).map { k in
            let th = 2 * Double.pi * Double(k) / Double(n), c = cos(th), s = sin(th), p = 2.0 / 2.6
            let ex = (c < 0 ? -1 : 1) * pow(abs(c), p), ey = (s < 0 ? -1 : 1) * pow(abs(s), p)
            let u = 0.5 + ex / 2
            let x = L / 2 + ex * (L / 2 - o) * sx, y = ey * (halfWidth(u) - o) * sy
            return Vec3(x, y, z(u))
        }
    }
    var rings: [[Vec3]] = [ring(0, sx: 0.68, sy: 0.68) { _ in 170 }, ring(0, sx: 0.85, sy: 0.88) { _ in 300 }]
    for k in 0...12 {
        let phi = -Double.pi / 2 + (Double.pi * 1.6) * Double(k) / 12
        rings.append(ring(R - R * cos(phi)) { tubRimTop($0) - R + R * sin(phi) })
    }
    rings.append(ring(2 * R + 6, sx: 0.97, sy: 0.97) { tubRimTop($0) - 120 })
    rings.append(ring(2 * R + 6, sx: 0.68, sy: 0.62) { _ in 205 })
    var m = TriMesh()
    for ringPts in rings { for v in ringPts { m.positions.append(v); m.normals.append(.unitZ) } }
    for j in 0..<(rings.count - 1) {
        for i in 0..<n {
            let a = UInt32(j * n + i), b = UInt32(j * n + (i + 1) % n), c = UInt32((j + 1) * n + (i + 1) % n), d = UInt32((j + 1) * n + i)
            m.indices += [a, b, c, a, c, d]
        }
    }
    m.computeFlatNormals()
    m.addFace(Polygon2(outer: rings[0].map(\.xy)).normalized(), on: Plane(origin: Vec3(0, 0, 170), normal: .unitZ), flip: true)
    m.addFace(Polygon2(outer: rings.last!.map(\.xy)).normalized(), on: Plane(origin: Vec3(0, 0, 205), normal: .unitZ))
    var feet = TriMesh()
    for (x, y) in [(L / 2 - 400, -190.0), (L / 2 - 400, 190.0), (L / 2 + 380, -170.0), (L / 2 + 380, 170.0)] {
        feet.append(TriMesh.box(origin: Vec3(x - 35, y - 35, 0), size: Vec3(70, 70, 180)))
    }
    m.append(feet, slot: 1)
    return m
}

let path = args.dropFirst().first.map { URL(fileURLWithPath: $0) }
switch command {
case "house":
    guard let path else { print("missing path"); exit(2) }
    let wrapper = try ModelFile.write(houseModel())
    try wrapper.write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "julieshouse":
    guard let path else { print("missing path"); exit(2) }
    try ModelFile.write(juliesHouseModel()).write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "kitchen":
    // Demo room with a preset kitchen: briscadctl kitchen <layout> <style> <out.briscad>
    let args2 = Array(args.dropFirst())
    guard args2.count >= 3, let layout = KitchenPresets.Layout(rawValue: args2[0]),
          let style = KitchenStyle.all.first(where: { $0.id == args2[1] }) else {
        print("usage: briscadctl kitchen <\(KitchenPresets.Layout.allCases.map(\.rawValue).joined(separator: "|"))> <\(KitchenStyle.all.map(\.id).joined(separator: "|"))> <out.briscad>")
        exit(2)
    }
    let out = URL(fileURLWithPath: args2[2])
    var kb = TransactionBuilder.standalone(Model())
    // A 5.8 × 4.6 m room with a window in the south wall and a door in the east wall.
    let W = 5800.0, D = 4600.0, T = 250.0, c = T / 2
    var room = WallSpec(points: [Vec2(c, c), Vec2(W - c, c), Vec2(W - c, D - c), Vec2(c, D - c)], closed: true, thickness: T, height: 2400, isExterior: true)
    room.openings = [
        WallOpening(kind: .window, segment: 0, offset: 1200, width: 2400, height: 1500, sill: 800, mullions: [1200]),
        WallOpening(kind: .door, segment: 1, offset: 600, width: 900, height: 2100, sill: 0, openAngle: 90),
    ]
    kb.insert(Entity(name: "Vegger", content: .parametric(.wall(room))))
    kb.insert(Entity(name: "Gulv", content: .parametric(.slab(SlabSpec(outline: [Vec2(0, 0), Vec2(W, 0), Vec2(W, D), Vec2(0, D)], thickness: 300, topZ: 0)))))
    var ceiling = Entity(name: "Himling", content: .parametric(.slab(SlabSpec(outline: [Vec2(0, 0), Vec2(W, 0), Vec2(W, D), Vec2(0, D)], thickness: 200, topZ: 2600))))
    ceiling.materials = [0: "plaster-white", 1: "plaster-white", 2: "plaster-white"]
    kb.insert(ceiling)
    let runs = KitchenPresets.runs(layout, origin: Vec2(T, T), width: W - 2 * T, depth: D - 2 * T)
    KitchenBuilder.build(name: "Kjøkken – \(style.name)", runs: runs, style: style, z: 0, into: &kb)
    kb.modifySettings { s in s.levels = [Level(name: "Kjøkken", elevation: 0, height: 2600)] }
    let wrapper = try ModelFile.write(kb.model)
    try wrapper.write(to: out, options: .atomic, originalContentsURL: nil)
    print("wrote \(out.path) (\(layout.title), \(style.name))")
case "tray":
    // Bathtub tray resting across a tub, with drinks in its pockets: briscadctl tray <out.briscad>
    guard let path else { print("usage: briscadctl tray <out.briscad>"); exit(2) }
    var tb = TransactionBuilder.standalone(Model())
    // Bathlife Ideal 1530 (owner's tub, from its dimension drawing): a freestanding slipper tub
    // on feet with a roll-top rim, 670 wide at the head, 620 at the foot and about 600 at the
    // waist, where the opening inside the roll is about 490.
    var tubEntity = Entity(name: "Badekar Bathlife Ideal 1530", content: .mesh(rollTopTub()))
    tubEntity.materials = [0: "ceramic-white", 1: "steel"]
    tb.insert(tubEntity)
    tb.insert(Entity(name: "Gulv", content: .parametric(.slab(SlabSpec(outline: [Vec2(-400, -1500), Vec2(2000, -1500), Vec2(2000, 700), Vec2(-400, 700)], thickness: 50, topZ: 0)))))
    let spec = TraySpec(material: "Termoeik", showContents: true)
    // Across the waist (x 840), its length spanning the tub, resting on the roll's crown, its
    // front edge towards the bather at the head end.
    let waistX = 0.55 * 1530.0
    tb.insert(Entity(name: "Badebrett", transform: .translation(Vec3(waistX - spec.depth / 2, spec.length / 2, tubRimTop(0.55) + spec.bumperHeight)) * .rotation(angle: -.pi / 2, axis: .unitZ),
                     content: .parametric(.tray(spec))))
    // The same tray empty, upside down on the floor beside the tub (cleats and bumpers up), and
    // one the right way up, to show the pockets.
    var empty = spec; empty.showContents = false
    tb.insert(Entity(name: "Badebrett (tomt)", transform: .translation(Vec3(1050, -1300, 0)), content: .parametric(.tray(empty))))
    tb.insert(Entity(name: "Badebrett (underside)", transform: .translation(Vec3(200, -1300, spec.thickness)) * .rotation(angle: .pi, axis: .unitX) * .translation(Vec3(0, -spec.depth, 0)),
                     content: .parametric(.tray(empty))))
    tb.modifySettings { s in s.levels = [Level(name: "Bad", elevation: 0, height: 2400)] }
    try ModelFile.write(tb.model).write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "breadboard":
    // A crumb-catching bread board on a worktop: briscadctl breadboard <out.briscad>
    guard let path else { print("usage: briscadctl breadboard <out.briscad>"); exit(2) }
    try ModelFile.write(breadBoardModel()).write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "campkit":
    // A birch cutting board and a salt and spice box for trips: briscadctl campkit <out.briscad>
    guard let path else { print("usage: briscadctl campkit <out.briscad>"); exit(2) }
    try ModelFile.write(campKitModel()).write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "chickencoop":
    // A chicken coop in the reference house's style; the house's file supplies the plinth's brick:
    // briscadctl chickencoop <out.briscad> [house.briscad]
    guard let path else { print("usage: briscadctl chickencoop <out.briscad> [house.briscad]"); exit(2) }
    let house = try args.dropFirst(2).first.map { try ModelFile.read(FileWrapper(url: URL(fileURLWithPath: $0))) }
    try ModelFile.write(chickenCoopModel(house: house)).write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "parts-drawing":
    // Workshop drawing (PDF) of an object built of named pieces: briscadctl parts-drawing <in.briscad> <out.pdf>
    guard let path, let out = args.dropFirst(2).first.map({ URL(fileURLWithPath: $0) }) else { print("usage: briscadctl parts-drawing <in.briscad> <out.pdf> [name-prefix]"); exit(2) }
    // An optional third argument keeps only the objects whose name starts with it.
    var model = try ModelFile.read(FileWrapper(url: path))
    if let only = args.dropFirst(3).first {
        model = model.subset(keeping: Set(model.allEntities.filter { $0.name.hasPrefix(only) }.map(\.id)))
    }
    var o = PartsDrawing.Options(); o.projectName = path.deletingPathExtension().lastPathComponent
    let named = model.allEntities.first { $0.content.isGroup } ?? model.allEntities.first { if case .mesh = $0.content { true } else { false } }
    o.title = "Arbeidstegning " + (named?.name ?? o.projectName)
    guard let page = PartsDrawing.page(for: model, options: o) else { print("ingen deler i modellen"); exit(1) }
    try PDFExporter.write([page], to: out)
    print("wrote \(out.path)")
case "tray-drawing":
    // Workshop drawing (PDF) of every tray in a model: briscadctl tray-drawing <in.briscad> <out.pdf>
    guard let path, let out = args.dropFirst(2).first.map({ URL(fileURLWithPath: $0) }) else { print("usage: briscadctl tray-drawing <in.briscad> <out.pdf> [name-prefix]"); exit(2) }
    // An optional third argument keeps only the objects whose name starts with it, as an export
    // of the selection in the app does.
    var model = try ModelFile.read(FileWrapper(url: path))
    if let only = args.dropFirst(3).first {
        model = model.subset(keeping: Set(model.allEntities.filter { $0.name.hasPrefix(only) }.map(\.id)))
    }
    var o = TrayDrawing.Options(); o.projectName = path.deletingPathExtension().lastPathComponent
    let pages = TrayDrawing.pages(for: model, options: o)
    try PDFExporter.write(pages, to: out)
    print("wrote \(out.path) (\(pages.count) sider)")
case "tray-variants":
    // Four tray designs on four copies of the owner's tub, each with its empty tray on the floor
    // in front: briscadctl tray-variants <out.briscad>
    guard let path else { print("usage: briscadctl tray-variants <out.briscad>"); exit(2) }
    var tb = TransactionBuilder.standalone(Model())
    // D: one row (beer, beer, pitcher, glass, beer, beer) on a slim 220 board.
    let rowY = 100.0
    let slim: [TraySpec.Pocket] = [
        .init(.can, at: Vec2(57.5, rowY), diameter: 75), .init(.bottle, at: Vec2(146.5, rowY), diameter: 75),
        .init(.pitcher, at: Vec2(260.5, rowY), diameter: 125, notchAngle: .pi / 2, notchWidth: 30, notchReach: 100),
        .init(.glass, at: Vec2(379.5, rowY), diameter: 85),
        .init(.can, at: Vec2(473.5, rowY), diameter: 75), .init(.can, at: Vec2(562.5, rowY), diameter: 75),
    ]
    // E: the end pieces hang outside the rim (outside 600 at the waist, 5 mm play each side).
    // Everything from one 20 mm board: the pitcher at one end (handle slot towards the bather),
    // four beers two by two at the other, and in the middle a slot along the back for a tablet
    // leaning back over the rear rail, with nothing in front of its screen.
    let framedPockets: [TraySpec.Pocket] = [
        .init(.pitcher, at: Vec2(92.5, 130), diameter: 125, notchAngle: -.pi / 2, notchWidth: 30, notchReach: 100),
        .init(.tablet, at: Vec2(300, 178), diameter: 12, slotLength: 270, slotLean: 15),
        .init(.can, at: Vec2(482.5, 67.5), diameter: 75), .init(.bottle, at: Vec2(482.5, 152.5), diameter: 75),
        .init(.can, at: Vec2(567.5, 67.5), diameter: 75), .init(.can, at: Vec2(567.5, 152.5), diameter: 75),
    ]
    let variants: [(String, TraySpec)] = [
        ("A Frest brett", TraySpec(style: .routed, material: "Termoeik", showContents: true)),
        ("B Lameller", TraySpec(style: .slatted, cleatLength: 260, material: "Termoeik", showContents: true)),
        ("C Brett med kant", TraySpec(style: .gallery, thickness: 15, cornerRadius: 4, material: "Termoeik", showContents: true)),
        ("D Smalt, limt i to lag", TraySpec(style: .laminated, depth: 220, thickness: 22, pocketDepth: 12, pockets: slim, cleatLength: 160, material: "Termoeik", showContents: true)),
        ("E Rammebrett med endestykker", TraySpec(style: .framed, railHeight: 5, railThickness: 20, endDrop: 35, endThickness: 20, length: 650, depth: 220,
                                                  thickness: 20, cornerRadius: 0, pocketDepth: 10, pockets: framedPockets, material: "Termoeik", showContents: true)),
    ]
    let waistX = 0.55 * 1530.0, spacing = 1500.0
    for (i, (name, spec)) in variants.enumerated() {
        let oy = Double(i) * spacing
        var tubEntity = Entity(name: "Badekar \(name.prefix(1))", transform: .translation(Vec3(0, oy, 0)), content: .mesh(rollTopTub()))
        tubEntity.materials = [0: "ceramic-white", 1: "steel"]
        tb.insert(tubEntity)
        tb.insert(Entity(name: name, transform: .translation(Vec3(waistX - spec.depth / 2, oy + spec.length / 2, tubRimTop(0.55) + spec.bumperHeight)) * .rotation(angle: -.pi / 2, axis: .unitZ),
                         content: .parametric(.tray(spec))))
        var empty = spec; empty.showContents = false
        tb.insert(Entity(name: "\(name) (tomt)", transform: .translation(Vec3(1850 + spec.depth, oy - spec.length / 2, spec.style == .framed ? spec.endDrop : 0)) * .rotation(angle: .pi / 2, axis: .unitZ),
                         content: .parametric(.tray(empty))))
    }
    tb.insert(Entity(name: "Gulv", content: .parametric(.slab(SlabSpec(outline: [Vec2(-400, -700), Vec2(2600, -700), Vec2(2600, 4 * spacing + 700), Vec2(-400, 4 * spacing + 700)], thickness: 50, topZ: 0)))))
    tb.modifySettings { s in s.levels = [Level(name: "Bad", elevation: 0, height: 2400)] }
    try ModelFile.write(tb.model).write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "sketch":
    guard let path else { print("missing path"); exit(2) }
    // Rough clicks (as a user would make them), then exact lengths typed for some sides.
    // The solver keeps lines horizontal/vertical and the walls follow the solved sketch.
    var sketch = Sketch2D(baseZ: 0, wallThickness: 250, wallHeight: 2400, wallsAreExterior: true)
    let p = [Vec2(0, 0), Vec2(8040, 60), Vec2(7980, 6050), Vec2(30, 5990)]
    var ids: [UUID] = []
    for i in 0..<4 { ids.append(sketch.addLine(from: p[i], to: p[(i + 1) % 4])) }
    sketch.points[0] = Sketch2D.Point(id: sketch.points[0].id, position: .zero, fixed: true)
    sketch.setLength(ids[0], 8000)
    sketch.setLength(ids[1], 6000)
    // A partition drawn roughly between the bottom and top walls, 3500 from the corner.
    let partition = sketch.addLine(from: Vec2(3480, 20), to: Vec2(3520, 5970))
    let pl = sketch.line(partition)!
    sketch.constrainToLine(point: pl.a, tolerance: 150)
    sketch.constrainToLine(point: pl.b, tolerance: 150)
    sketch.setDistance(from: sketch.points[0].id, to: pl.a, 3500)
    let solved = MainActor.assumeIsolated { SketchSolver.solve(sketch) }
    print("løst: \(solved.converged), maks avvik \(String(format: "%.3f", solved.maxResidual)) mm")
    var builder = TransactionBuilder.standalone(Model())
    let sketchEntity = builder.insert(Entity(name: "Skisse", content: .parametric(.sketch(solved.sketch))))
    for (i, var spec) in SketchGenerator.walls(from: solved.sketch).enumerated() {
        if spec.closed { spec.openings.append(WallOpening(kind: .door, segment: 0, offset: 1000, width: 900, height: 2100, sill: 0)) }
        builder.insert(Entity(name: "Vegg fra skisse \(i + 1)", content: .parametric(.wall(spec))), parent: sketchEntity)
    }
    for l in solved.sketch.lines { print("  linje \(String(format: "%.1f", solved.sketch.lineLength(l.id))) mm") }
    let wrapper = try ModelFile.write(builder.model)
    try wrapper.write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "openings":
    // Debug: every opening outline (mid-wall) in world coordinates.
    guard let path else { print("missing path"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    for e in model.allEntities {
        guard let w = e.content.wall else { continue }
        let t = model.worldTransform(of: e.id)
        for (kind, pts) in WallGenerator.generate(w).openingOutlines {
            let wp = pts.map { t.apply(toPoint: $0) }
            print("\(e.name) \(kind): " + wp.map { String(format: "(%.0f,%.0f,%.0f)", $0.x, $0.y, $0.z) }.joined(separator: " "))
        }
    }
case "sample":
    guard let path else { print("missing path"); exit(2) }
    let wrapper = try ModelFile.write(sampleModel())
    try wrapper.write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
case "rooms":
    guard let path else { print("missing path"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    let t0 = Date()
    let (rooms, results) = MainActor.assumeIsolated { FactsBuilder.evaluate(model) }
    let t1 = Date()
    _ = MainActor.assumeIsolated { model.detectRooms() }
    let t2 = Date()
    _ = MainActor.assumeIsolated { FactsBuilder.build(model) }
    let t3 = Date()
    _ = try? RuleSet.bundled(model.settings.compliance.ruleSet)
    let t4 = Date()
    print(String(format: "evaluert på %.0f ms (rom %.0f, fakta %.0f, regelsett %.0f)", t1.timeIntervalSince(t0) * 1000,
                 t2.timeIntervalSince(t1) * 1000, t3.timeIntervalSince(t2) * 1000, t4.timeIntervalSince(t3) * 1000))
    for level in model.settings.sortedLevels {
        let mine = rooms.filter { abs($0.z - level.elevation) <= 50 }
        print("\(level.name) (z=\(Int(level.elevation))): \(mine.count) rom, netto \(String(format: "%.2f", mine.reduce(0) { $0 + $1.areaSquareMetres })) m², BRA \(String(format: "%.1f", model.grossInternalArea(level: level) / 1_000_000)) m²")
        for r in mine {
            let a = model.settings.annotation(for: r.polygon, z: r.z)
            let fails = results.filter { $0.subjectID == "room-\(r.id)" && $0.status == .fail }.count
            print(String(format: "  - %@ %.2f m²%@", a?.name ?? "Rom \(r.id + 1)", r.areaSquareMetres, fails > 0 ? "  ⚠︎ \(fails)" : ""))
        }
    }
    for x in results where x.status == .fail { print("AVVIK \(x.rule.source) \(x.subjectName): \(x.message)") }
case "plan":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl plan <in.briscad> <out.pdf>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    var options = PlanDrawing.Options()
    options.projectName = path.deletingPathExtension().lastPathComponent
    let pages = MainActor.assumeIsolated { PlanDrawing.pages(for: model, options: options) }
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
case "dxf":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl dxf <in.briscad> <out-prefix>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    let pages = MainActor.assumeIsolated { PlanDrawing.pages(for: model) }
    for (i, page) in pages.enumerated() {
        let url = URL(fileURLWithPath: "\(out)-\(i + 1).dxf")
        try DXFExporter.write(page, to: url, scale: 100)
        print("wrote \(url.path)")
    }
case "facades":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl facades <in.briscad> <out.pdf>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    var options = ElevationDrawing.Options()
    options.projectName = path.deletingPathExtension().lastPathComponent
    let pages = ElevationDrawing.facades(for: model, options: options)
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
case "section":
    let rest = Array(args.dropFirst(2))
    guard let path, rest.count >= 3, let dist = Double(rest[2]), rest[1] == "plan" || ElevationDrawing.Direction(rawValue: rest[1]) != nil else {
        print("usage: briscadctl section <in.briscad> <out.pdf> <north|south|east|west|plan> <distance-mm | cut height>"); exit(2)
    }
    let model = try ModelFile.read(FileWrapper(url: path))
    var options = ElevationDrawing.Options()
    options.projectName = path.deletingPathExtension().lastPathComponent
    let page: DrawingPage
    if rest[1] == "plan" {
        page = ElevationDrawing.section(for: model, planePoint: Vec3(0, 0, dist), normal: .unitZ, title: "Horisontalsnitt \(Int(dist)) mm", options: options)
    } else {
        let dir = ElevationDrawing.Direction(rawValue: rest[1])!
        page = ElevationDrawing.section(for: model, planePoint: dir.viewDirection * dist, normal: -dir.viewDirection, title: "Snitt (\(dir.title.lowercased()), \(Int(dist)) mm)", options: options)
    }
    try PDFExporter.write([page], to: URL(fileURLWithPath: rest[0]))
    print("wrote \(rest[0])")
case "import-dxf":
    let rest = Array(args.dropFirst(2))
    guard let path, let out = rest.first else { print("usage: briscadctl import-dxf <in.dxf|in.dwg> <out.briscad> [scale]"); exit(2) }
    let scale = rest.count > 1 ? Double(rest[1]) ?? 1 : 1
    let source = path.pathExtension.lowercased() == "dwg" ? try DWGConverter.convert(path) : path
    let drawing = DXFImporter.parse(try String(contentsOf: source, encoding: .utf8))
    var model = Model()
    var b = TransactionBuilder.standalone(model)
    for e in DXFImporter.entities(for: drawing, scale: scale) { b.insert(e) }
    model = b.model
    try ModelFile.write(model).write(to: URL(fileURLWithPath: out), options: .atomic, originalContentsURL: nil)
    print("imported \(drawing.segments.count) segments on \(drawing.layers.count) layers → \(out)")
case "export":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl export <in.briscad> <out.obj|usdz|glb|gltf|ifc|stl> [name-prefix]"); exit(2) }
    // An optional third argument keeps only the objects whose name starts with it.
    var model = try ModelFile.read(FileWrapper(url: path))
    if let only = args.dropFirst(3).first {
        model = model.subset(keeping: Set(model.allEntities.filter { $0.name.hasPrefix(only) }.map(\.id)))
    }
    try MeshExporter.export(model, to: URL(fileURLWithPath: out))
    print("wrote \(out)")
case "report":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl report <in.briscad> <out.pdf>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    let pages = MainActor.assumeIsolated { Reports.compliancePages(model: model, projectName: path.deletingPathExtension().lastPathComponent) }
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
case "render":
    // briscadctl render <in.briscad> <out.png> [--eye x,y,z] [--target x,y,z] [--fov deg] [--size WxH] [--samples n] [--sun az,el]
    // Photorealistic still through Blender (the app's Render command), millimetres.
    let rest = Array(args.dropFirst(2))
    guard let path, let outPath = rest.first else { print("usage: briscadctl render <in.briscad> <out.png> [--eye x,y,z] [--target x,y,z] [--fov deg] [--size WxH] [--samples n] [--sun az,el]"); exit(2) }
    func opt(_ k: String) -> String? { rest.firstIndex(of: k).flatMap { rest.indices.contains($0 + 1) ? rest[$0 + 1] : nil } }
    func v3(_ s: String?, _ d: Vec3) -> Vec3 { let n = (s ?? "").split(separator: ",").compactMap { Double($0) }; return n.count == 3 ? Vec3(n[0], n[1], n[2]) : d }
    let model = try ModelFile.read(FileWrapper(url: path))
    let size = (opt("--size") ?? "1920x1200").lowercased().split(separator: "x").compactMap { Int($0) }
    let sun = (opt("--sun") ?? "255,18").split(separator: ",").compactMap { Double($0) }
    let req = PhotoRenderer.Request(eye: v3(opt("--eye"), Vec3(750, 850, 4120)), target: v3(opt("--target"), Vec3(5200, 4600, 4120)),
                                    fovY: (opt("--fov").flatMap(Double.init) ?? 70) * .pi / 180,
                                    width: size.first ?? 1920, height: size.count > 1 ? size[1] : 1200, samples: opt("--samples").flatMap(Int.init) ?? 128,
                                    sunAzimuth: sun.first ?? 255, sunElevation: sun.count > 1 ? sun[1] : 18)
    let last = Locked(-1)
    let done = DispatchSemaphore(value: 0)
    let failure = LockedError()
    let out = URL(fileURLWithPath: outPath)
    Task.detached {
        do {
            _ = try await PhotoRenderer().render(model, req, to: out) { f, status in
                let pct = Int(f * 100)
                if last.swap(pct) / 10 != pct / 10 { print("\(pct) % \(status)") }
            }
        } catch { failure.set(error) }
        done.signal()
    }
    done.wait()
    if let e = failure.get() { print("render failed: \(e)"); exit(1) }
    print("wrote \(out.path)")
case "import-model":
    // briscadctl import-model <in.briscad> <out.briscad> <model.(zip|blend|fbx|obj|glb|gltf)> --name <name> --at x,y,z [--facing deg] [--scale f] [--no-tag]
    // Converts with Blender when needed, then places the model standing at `at`, its front
    // turned to `facing` degrees (0: as modelled), on the furnishing tag unless --no-tag.
    let rest = Array(args.dropFirst(2))
    guard let path, rest.count >= 2 else {
        print("usage: briscadctl import-model <in.briscad> <out.briscad> <model> --name <name> --at x,y,z [--facing deg] [--no-tag]"); exit(2)
    }
    func opt(_ k: String) -> String? { rest.firstIndex(of: k).flatMap { rest.indices.contains($0 + 1) ? rest[$0 + 1] : nil } }
    let src = URL(fileURLWithPath: rest[1])
    let name = opt("--name") ?? src.deletingPathExtension().lastPathComponent
    let at = (opt("--at") ?? "0,0,0").split(separator: ",").compactMap { Double($0) }
    let facing = (opt("--facing").flatMap(Double.init) ?? 0) * .pi / 180
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-import-\(UUID().uuidString)")
    let glb = try BlenderConverter.glb(for: src, workDir: work)
    var r = try GLTFImporter.read(glb)
    // Size: an explicit --scale, else a model over 10 m (a file in centimetres or millimetres
    // read as metres) is brought down by powers of ten.
    var scale = opt("--scale").flatMap(Double.init) ?? 1
    if opt("--scale") == nil {
        while max(r.size.x, r.size.y, r.size.z) * scale > 10_000 { scale /= 10 }
        if scale != 1 { print("Merk: modellen var \(Int(max(r.size.x, r.size.y, r.size.z))) mm stor; skalert × \(scale) (overstyr med --scale)") }
    }
    if scale != 1 {
        r.mesh = r.mesh.transformed(by: .scale(Vec3(scale, scale, scale)))
        r.size = r.size * scale
    }
    var b = TransactionBuilder.standalone(try ModelFile.read(FileWrapper(url: path)))
    var tagID: UUID? = nil
    if !rest.contains("--no-tag") {
        if let t = b.model.settings.tags.first(where: { $0.name == "Møblering" }) { tagID = t.id } else {
            let t = Tag(name: "Møblering"); tagID = t.id
            b.modifySettings { $0.tags.append(t) }
        }
    }
    // Replace an earlier import of the same name (re-running a build script).
    for e in b.model.allEntities where e.name == name && e.content.isMesh { b.remove(e.id) }
    ModelImporter.insert(r, name: name, at: Vec3(at.count > 0 ? at[0] : 0, at.count > 1 ? at[1] : 0, at.count > 2 ? at[2] : 0),
                         facing: facing, tag: tagID, materialKey: src.deletingPathExtension().lastPathComponent, into: &b)
    let out = URL(fileURLWithPath: rest[0])
    try ModelFile.write(b.model).write(to: out, options: .atomic, originalContentsURL: nil)
    print("«\(name)»: \(r.mesh.triangleCount) trekanter, \(r.materials.count) materialer, \(Int(r.size.x)) × \(Int(r.size.y)) × \(Int(r.size.z)) mm → \(out.path)")
    try? FileManager.default.removeItem(at: work)
case "texture":
    // briscadctl texture <in.briscad> <out.briscad> <image-or-folder>=<name-prefix>[,prefix…]:<slot>[,slot…] …
    // A bare <image-or-folder> only imports the material.
    let rest = Array(args.dropFirst(2))
    guard let path, rest.count >= 2 else { print("usage: briscadctl texture <in.briscad> <out.briscad> <folder>=<prefix,…>:<slot,…> …"); exit(2) }
    var b = TransactionBuilder.standalone(try ModelFile.read(FileWrapper(url: path)))
    for spec in rest.dropFirst() {
        let parts = spec.split(separator: "=", maxSplits: 1).map(String.init)
        var r = try loadTexture(parts[0])
        if let existing = b.model.settings.customMaterials.first(where: { $0.name == r.material.name }) {
            r.material = existing
        } else {
            b.setAsset(r.assetName, r.data)
            b.modifySettings { $0.customMaterials.append(r.material) }
        }
        var painted = 0
        if parts.count == 2 {
            let target = parts[1].split(separator: ":").map(String.init)
            let prefixes = target[0].split(separator: ",").map(String.init)
            let slots = target.count > 1 ? target[1].split(separator: ",").compactMap { Int($0) } : [0]
            // "@kjøkken" targets every cabinet.
            // "@møbler" targets every piece of furniture with wood (not rugs, curtains or plants).
            let isWoodFurniture = { (e: Entity) -> Bool in e.content.furniture.map { ![.rug, .curtain, .plant].contains($0.kind) } ?? false }
            for e in b.model.allEntities where prefixes.contains(where: { e.name.hasPrefix($0) }) || (prefixes.contains("@kjøkken") && e.content.cabinet != nil)
                || (prefixes.contains("@møbler") && isWoodFurniture(e)) {
                for slot in slots { b.setMaterial(e.id, slot: slot, r.material.id) }
                painted += 1
            }
        }
        print("«\(r.material.name)» flis \(Int(r.material.scale)) mm → \(painted) objekter")
    }
    try ModelFile.write(b.model).write(to: URL(fileURLWithPath: rest[0]), options: .atomic, originalContentsURL: nil)
    print("wrote \(rest[0])")
case "floor-finish":
    // briscadctl floor-finish <in.briscad> <out.briscad> <room name> <scan folder | image | material id>
    let rest = Array(args.dropFirst(2))
    guard let path, rest.count >= 3 else { print("usage: briscadctl floor-finish <in.briscad> <out.briscad> <room name> <folder|image|material-id>"); exit(2) }
    var b = TransactionBuilder.standalone(try ModelFile.read(FileWrapper(url: path)))
    let material: BriscadCore.Material
    if let m = b.model.settings.material(rest[2]) {
        material = m
    } else {
        var r = try loadTexture(rest[2])
        if let existing = b.model.settings.customMaterials.first(where: { $0.name == r.material.name }) { r.material = existing } else {
            b.setAsset(r.assetName, r.data)
            b.modifySettings { $0.customMaterials.append(r.material) }
        }
        material = r.material
    }
    let rooms = b.model.settings.rooms.filter { $0.name == rest[1] }
    guard !rooms.isEmpty else { print("fant ikke rommet «\(rest[1])»"); exit(1) }
    for a in rooms { FloorFinish.apply(material, at: a.anchor, z: a.z, into: &b) }
    try ModelFile.write(b.model).write(to: URL(fileURLWithPath: rest[0]), options: .atomic, originalContentsURL: nil)
    print("«\(material.name)» i \(rest[1]) → \(rest[0])")
case "wall-finish":
    // briscadctl wall-finish <in.briscad> <out.briscad> <room name> <scan folder | image | material id> [height]
    let rest = Array(args.dropFirst(2))
    guard let path, rest.count >= 3 else { print("usage: briscadctl wall-finish <in> <out> <room name> <folder|image|material-id> [height]"); exit(2) }
    var b = TransactionBuilder.standalone(try ModelFile.read(FileWrapper(url: path)))
    let material: BriscadCore.Material
    if let m = b.model.settings.material(rest[2]) { material = m } else {
        var r = try loadTexture(rest[2])
        if let existing = b.model.settings.customMaterials.first(where: { $0.name == r.material.name }) { r.material = existing } else {
            b.setAsset(r.assetName, r.data)
            b.modifySettings { $0.customMaterials.append(r.material) }
        }
        material = r.material
    }
    let height = rest.count > 3 ? Double(rest[3]) : nil
    // Several rooms may share a name (Bad on two floors): finish each of them.
    let anns = b.model.settings.rooms.filter { $0.name == rest[1] }
    guard !anns.isEmpty else { print("fant ikke rommet «\(rest[1])»"); exit(1) }
    for a in anns { WallFinish.apply(material, at: a.anchor, z: a.z, height: height, into: &b) }
    try ModelFile.write(b.model).write(to: URL(fileURLWithPath: rest[0]), options: .atomic, originalContentsURL: nil)
    print("«\(material.name)» på veggene i \(anns.count) rom «\(rest[1])» → \(rest[0])")
case "kitchen-elevations":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl kitchen-elevations <in.briscad> <out.pdf>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    var options = KitchenElevation.Options()
    options.projectName = path.deletingPathExtension().lastPathComponent
    let pages = KitchenElevation.pages(for: model, options: options)
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
case "cutlist":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl cutlist <in.briscad> <out.pdf> [name-prefix]"); exit(2) }
    // An optional third argument keeps only the objects whose name starts with it.
    var model = try ModelFile.read(FileWrapper(url: path))
    if let only = args.dropFirst(3).first {
        model = model.subset(keeping: Set(model.allEntities.filter { $0.name.hasPrefix(only) }.map(\.id)))
    }
    let pages = Reports.cutListPages(model: model, projectName: path.deletingPathExtension().lastPathComponent)
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
case "headroom":
    guard let path else { exit(2) }
    let m = try ModelFile.read(FileWrapper(url: path)); debugBalusters(m)
case "info":
    guard let path else { print("missing path"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    func visit(_ id: EntityID, depth: Int) {
        for e in model.children(of: id) {
            let b = model.worldBounds(of: e.id)
            let size = b.isEmpty ? "" : "  \(Int(b.size.x))×\(Int(b.size.y))×\(Int(b.size.z)) mm"
            print(String(repeating: "  ", count: depth) + "- \(e.name)\(size)")
            visit(e.id, depth: depth + 1)
        }
    }
    visit(model.rootID, depth: 0)
default:
    print("unknown command \(command)")
    exit(2)
}


final class LockedError: @unchecked Sendable {
    private let lock = NSLock(); private var e: Error?
    func set(_ x: Error) { lock.lock(); e = x; lock.unlock() }
    func get() -> Error? { lock.lock(); defer { lock.unlock() }; return e }
}

/// A value shared with callbacks on other threads.
final class Locked: @unchecked Sendable {
    private let lock = NSLock(); private var v: Int
    init(_ v: Int) { self.v = v }
    /// Stores `new`, returning the old value.
    func swap(_ new: Int) -> Int { lock.lock(); defer { lock.unlock() }; let o = v; v = new; return o }
}
