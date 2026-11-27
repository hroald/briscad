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
func houseModel() -> Model {
    var model = Model()
    var b = TransactionBuilder.standalone(model)

    let L1 = 0.0, L2 = 2700.0, L3 = 5150.0
    let W = 13800.0, D = 8000.0, T = 250.0
    let c = T / 2
    // Exterior centreline, counter-clockwise from the south-west corner. Segment 0 = south
    // (west→east), 1 = east (south→north), 2 = north (east→west), 3 = west (north→south).
    // Offsets along a segment are measured from its start, i.e. chain position − 125.
    let outline = [Vec2(c, c), Vec2(W - c, c), Vec2(W - c, D - c), Vec2(c, D - c)]
    let inL = T, inR = W - T, inT = D - T   // inner faces: 250, 13550, 7750
    let o = 50.0                             // partitions overlap into the walls they meet
    let tan30 = tan(30 * Double.pi / 180)

    func wall(_ name: String, _ pts: [Vec2], closed: Bool = false, t: Double = 100, h: Double, z: Double,
              exterior: Bool = false, openings: [WallOpening] = [], gables: [Int: WallSpec.Gable] = [:]) {
        var spec = WallSpec(points: pts, closed: closed, thickness: t, height: h, baseZ: z, isExterior: exterior)
        spec.openings = openings
        spec.gables = gables
        b.insert(Entity(name: name, content: .parametric(.wall(spec))))
    }
    func win(_ seg: Int, at chain: Double, w: Double, h: Double, sill: Double, shape: OpeningShape = .rectangle) -> WallOpening {
        WallOpening(kind: .window, segment: seg, offset: chain - c, width: w, height: h, sill: sill, shape: shape)
    }
    func door(_ seg: Int, at chain: Double, w: Double, h: Double = 2100, hinge: WallOpening.Hinge = .left) -> WallOpening {
        WallOpening(kind: .door, segment: seg, offset: chain - c, width: w, height: h, sill: 0, hinge: hinge)
    }

    // ---- 1. etasje ----
    // South chain: 25 | 100 | 115 | 80 | 293 | 80 | 110 | 80 | 25 | 100 | 125 | 80 | 167 (heights 210 / 140).
    // West chain from the south: 25 | 115 | 120 (140 high) | … . No openings north or east.
    wall("Yttervegg 1. etg", outline, closed: true, t: T, h: 2400, z: L1, exterior: true, openings: [
        door(0, at: 250, w: 1000),                          // inngangsdør, ytter gang
        win(0, at: 2400, w: 800, h: 1400, sill: 600),       // sov 1
        win(0, at: 6130, w: 800, h: 1400, sill: 600),       // sov 2
        win(0, at: 8030, w: 800, h: 1400, sill: 600),       // stue
        door(0, at: 9080, w: 1000),                         // terrassedør stue
        win(0, at: 11330, w: 800, h: 1400, sill: 600),      // fremtidig sov
        win(3, at: D - 2600, w: 1200, h: 1400, sill: 600),  // ytter gang, vestvegg (140–260 from south)
    ])
    // Rooms: ytter gang | sov | sov | stue | fremt. sov in front (370 deep), gang 130, vask/tek 230.
    wall("Innervegg gang 1. etg", [Vec2(inL - o, 4000), Vec2(inR + o, 4000)], h: 2400, z: L1, openings: [
        .door(segment: 0, offset: 500, width: 800),      // ytter gang → gang
        .door(segment: 0, offset: 2700, width: 800),     // sov 1
        .door(segment: 0, offset: 5170, width: 800),     // sov 2
        .door(segment: 0, offset: 7300, width: 1600),    // stue, dobbel
        .door(segment: 0, offset: 11000, width: 800),    // fremtidig sov
    ])
    for (i, x) in [1890.0, 4600, 7240, 11070].enumerated() {
        wall("Skillevegg \(i + 1) 1. etg", [Vec2(x, inL - o), Vec2(x, 4000 + o)], h: 2400, z: L1)
    }
    wall("Innervegg vask/tek", [Vec2(inL - o, 5400), Vec2(6750 + o, 5400)], h: 2400, z: L1,
         openings: [.door(segment: 0, offset: 2400, width: 800)])
    wall("Trappevegg vest 1. etg", [Vec2(6750, 5400 - o), Vec2(6750, inT + o)], h: 2400, z: L1)
    wall("Trappevegg øst 1. etg", [Vec2(9850, 5400 - o), Vec2(9850, inT + o)], h: 2400, z: L1)
    wall("Badvegg 1. etg", [Vec2(10990, 4000 - o), Vec2(10990, inT + o)], h: 2400, z: L1,
         openings: [.door(segment: 0, offset: 1650, width: 800)])

    // ---- 2. etasje ----
    // South chain: 190 | 120 | 135 | 250 | 55 | 80 | 244 | 80 | 226 (heights 230 / 230 / 230 / 130 / 130);
    // the first two are the glass corner. West chain from the north: 25 | 270 | 100 (door) | 10 | 220 | 175.
    // East chain from the north: 295 | 100 (200 high) | 405. North: no openings.
    wall("Yttervegg 2. etg", outline, closed: true, t: T, h: 2300, z: L2, exterior: true, openings: [
        win(0, at: 125, w: 1775, h: 2300, sill: 0),          // hjørnevindu sør, 0–190
        win(0, at: 1900, w: 1200, h: 2300, sill: 0),         // 190–310
        door(0, at: 4450, w: 2500, h: 2300),                 // terrassedør 250 × 230
        win(0, at: 7500, w: 800, h: 1300, sill: 900),        // bad
        win(0, at: 10740, w: 800, h: 1300, sill: 900),       // bad / garderobe
        win(1, at: 4050, w: 1000, h: 2000, sill: 100),       // sov, østvegg (295–395 from north)
        door(3, at: 2950, w: 1000, h: 2300),                 // kjøkkendør vest (295–395 from north)
        win(3, at: 4050, w: 2200, h: 2300, sill: 0),         // 405–625 from north
        win(3, at: 6250, w: 1750, h: 2300, sill: 0),         // 625–800: hjørnevindu vest
    ])
    // Chain south: 25 | 955 | 10 | 195 | 10 | 160 | 25 → stair/bad wall at 980–990, garderobe wall at 1185–1195.
    wall("Innervegg stue/bad 2. etg", [Vec2(9850, inL - o), Vec2(9850, inT + o)], h: 2300, z: L2, openings: [
        .door(segment: 0, offset: 2950, width: 800),     // bad
        .door(segment: 0, offset: 5130, width: 800),     // sov
    ])
    wall("Innervegg sov 2. etg", [Vec2(9850 - o, 4000), Vec2(inR + o, 4000)], h: 2300, z: L2,
         openings: [.door(segment: 0, offset: 1100, width: 800)])   // garderobe fra sov
    wall("Garderobevegg vest", [Vec2(11900, 1500 - o), Vec2(11900, 4000 + o)], h: 2300, z: L2)
    wall("Garderobevegg sør", [Vec2(11900 - o, 1500), Vec2(inR + o, 1500)], h: 2300, z: L2)

    // ---- 3. etasje: knee walls 1560, gables east and west rising to the ridge at y = 4000 ----
    let knee = 1560.0
    let ridge = knee + 4000 * tan30                      // 3869 above the loft floor
    let segLen = D - 2 * c                               // 7750 along the gable walls
    func roofAt(fromCorner s: Double) -> Double { knee + min(s, D - s) * tan30 }   // s measured from an outer corner
    let frame = 150.0, sill3 = 100.0
    // West chain from the south: 175 | 220 | 10 | 100 | 270 | 25 → glazing 0–505 from the south.
    // East chain from the south: 25 | 170 | 100 | 100 | 10 | 100 | 270 | 25 → glazing 195–505 from the south.
    // South chain from the west: 190 | 120 | 1045 | 25 → glass 0–310 above the double-height stue.
    wall("Yttervegg 3. etg", outline, closed: true, t: T, h: knee, z: L3, exterior: true, openings: [
        win(0, at: 125, w: 2975, h: knee - sill3 - 100, sill: sill3),
        WallOpening(kind: .window, segment: 1, offset: 1950 - c, width: 3100,
                    height: ridge - sill3 - frame, sill: sill3,
                    shape: .gable(leftHeight: roofAt(fromCorner: 1950) - sill3 - frame,
                                  rightHeight: roofAt(fromCorner: 5050) - sill3 - frame, peak: (4000 - 1950) / 3100)),
        // West wall from the north: 295–405 (crosses the ridge), 405–625, 625–800.
        WallOpening(kind: .window, segment: 3, offset: 2950 - c, width: 1100,
                    height: ridge - sill3 - frame, sill: sill3,
                    shape: .gable(leftHeight: roofAt(fromCorner: 2950) - sill3 - frame,
                                  rightHeight: roofAt(fromCorner: 4050) - sill3 - frame, peak: (4000 - 2950) / 1100)),
        WallOpening(kind: .window, segment: 3, offset: 4050 - c, width: 2200,
                    height: roofAt(fromCorner: 4050) - sill3 - frame, sill: sill3,
                    shape: .trapezoid(leftHeight: roofAt(fromCorner: 4050) - sill3 - frame,
                                      rightHeight: roofAt(fromCorner: 6250) - sill3 - frame)),
        WallOpening(kind: .window, segment: 3, offset: 6250 - c, width: 1750,
                    height: roofAt(fromCorner: 6250) - sill3 - frame, sill: sill3,
                    shape: .trapezoid(leftHeight: roofAt(fromCorner: 6250) - sill3 - frame,
                                      rightHeight: knee - sill3 - frame)),
    ], gables: [
        1: .init(ridgeOffset: segLen / 2, ridgeHeight: ridge),
        3: .init(ridgeOffset: segLen / 2, ridgeHeight: ridge),
    ])
    b.insert(Entity(name: "Tak", content: .parametric(.roof(RoofSpec(
        origin: Vec2(0, 0), size: Vec2(W, D), ridgeAlongX: true, eaveHeight: knee, baseZ: L3, pitch: 30, overhang: 500, thickness: 250)))))

    // Floors. Ground slab in concrete; joist floors above with openings for the stair
    // wells and the double-height void over the living room (OPENT on the loft plan).
    let footprint = [Vec2(0, 0), Vec2(W, 0), Vec2(W, D), Vec2(0, D)]
    b.insert(Entity(name: "Gulv 1. etg", content: .parametric(.slab(SlabSpec(outline: footprint, thickness: 300, topZ: L1, construction: .concrete)))))
    b.insert(Entity(name: "Dekke 2. etg", content: .parametric(.slab(SlabSpec(outline: footprint, holes: [
        [Vec2(6800, 5450), Vec2(9800, 5450), Vec2(9800, 7750), Vec2(6800, 7750)],          // trappeåpning 1.–2. etg
    ], thickness: 300, topZ: L2)))))
    b.insert(Entity(name: "Dekke 3. etg", content: .parametric(.slab(SlabSpec(outline: footprint, holes: [
        [Vec2(3000, 1700), Vec2(7100, 1700), Vec2(7100, 6200), Vec2(3000, 6200)],          // opent over stue
        [Vec2(9000, 900), Vec2(9800, 900), Vec2(9800, 3700), Vec2(9000, 3700)],            // trappeåpning 2.–3. etg
    ], thickness: 150, topZ: L3)))))

    // Stairs. 1→2: L-shaped in the 3.0 × 2.3 m well (x 680–980, y 545–775), climbing north
    // along the west side then east along the north wall; 15 risers of 180, going 280.
    b.insert(Entity(name: "Trapp 1.–2. etg", content: .parametric(.stair(StairSpec(
        kind: .lShapedWinder, origin: Vec2(7700, 5450), direction: .pi / 2, turnsLeft: false, baseZ: L1, totalRise: L2 - L1,
        width: 900, riserCount: 15, going: 280, firstFlightSteps: 4, handrailLeft: true, handrailRight: true)))))
    // 2→3: straight bitrapp 800 wide along the bath wall (x 900–980), from y ≈ 40 northwards.
    b.insert(Entity(name: "Trapp 2.–3. etg", content: .parametric(.stair(StairSpec(
        kind: .straight, origin: Vec2(9800, 400), direction: .pi / 2, baseZ: L2, totalRise: L3 - L2,
        width: 800, riserCount: 14, going: 254, handrailLeft: true, handrailRight: false)))))

    // Terraces (200 deep, from x = 390 to the east end) and the posts carrying the roof over them.
    b.insert(Entity(name: "Terrasse 1. etg", transform: .translation(Vec3(3900, -2000, -150)), content: .box(size: Vec3(W - 3900, 2000, 150))))
    b.insert(Entity(name: "Terrasse 2. etg", transform: .translation(Vec3(3900, -2000, L2 - 150)), content: .box(size: Vec3(W - 3900, 2000, 150))))
    for (i, x) in [4060.0, 7280, 10540, W - 150].enumerated() {
        b.insert(Entity(name: "Stolpe \(i + 1)", transform: .translation(Vec3(x - 75, -2000, 0)), content: .box(size: Vec3(150, 150, L3 + knee))))
    }

    // Kitchen on the second floor: a run of base cabinets along the north wall (backs
    // against the inner face at y = 7750), wall cabinets above, and an island.
    func cabinet(_ name: String, _ spec: CabinetSpec, at p: Vec2, angle: Double, parent: EntityID) {
        b.insert(Entity(name: name, transform: .translation(Vec3(p.x, p.y, L2)) * .rotation(angle: angle, axis: .unitZ),
                        content: .parametric(.cabinet(spec))), parent: parent)
    }
    let kitchen = b.insert(Entity(name: "Kjøkken", content: .group))
    // Along the north wall the front faces south: local +y (back) must point north, so the
    // local x axis points west: rotate 180° and walk from east to west.
    var x = 5500.0
    let run: [(String, CabinetSpec)] = [
        ("Benkeskap 600", CabinetSpec(kind: .base, width: 600)),
        ("Skuffeskap 600", CabinetSpec(kind: .drawerBase, width: 600)),
        ("Oppvaskskap 800", CabinetSpec(kind: .sinkBase, width: 800)),
        ("Benkeskap 600 ", CabinetSpec(kind: .base, width: 600)),
        ("Skuffeskap 800", CabinetSpec(kind: .drawerBase, width: 800)),
        ("Benkeskap 400", CabinetSpec(kind: .base, width: 400)),
        ("Benkeskap 600  ", CabinetSpec(kind: .base, width: 600)),
        ("Høyskap 600", CabinetSpec(kind: .tall, width: 600)),
    ]
    for (name, spec) in run {
        cabinet(name, spec, at: Vec2(x, inT), angle: .pi, parent: kitchen)
        x -= spec.width
    }
    var wx = 5500.0
    for w in [600.0, 800, 600, 800, 600] {
        cabinet("Overskap \(Int(w))", CabinetSpec(kind: .wall, width: w, height: 900, mountHeight: 1450), at: Vec2(wx, inT), angle: .pi, parent: kitchen)
        wx -= w
    }
    // Island: four cabinets facing south, worktop pieces joined.
    let island = b.insert(Entity(name: "Kjøkkenøy", content: .group))
    var ix = 1600.0
    for w in [800.0, 800, 800, 900] {
        cabinet("Øyskap \(Int(w))", CabinetSpec(kind: .drawerBase, width: w, depth: 900, drawers: 2), at: Vec2(ix, 4000), angle: 0, parent: island)
        ix += w
    }

    b.modifySettings { s in
        s.levels = [
            Level(name: "1. etasje", elevation: L1, height: L2 - L1),
            Level(name: "2. etasje", elevation: L2, height: L3 - L2),
            Level(name: "3. etasje (hems)", elevation: L3, height: ridge),
        ]
        s.rooms = [
            RoomAnnotation(anchor: Vec2(1000, 2000), z: L1, name: "Ytter gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(3200, 2000), z: L1, name: "Sov 1", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(5900, 2000), z: L1, name: "Sov 2", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(9100, 2000), z: L1, name: "Stue", usage: .oppholdsrom),
            RoomAnnotation(anchor: Vec2(12300, 2000), z: L1, name: "Fremtidig sov", usage: .soverom, beds: 2),
            RoomAnnotation(anchor: Vec2(5000, 4700), z: L1, name: "Gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(3000, 6500), z: L1, name: "Vask / teknisk", usage: .vaskerom),
            RoomAnnotation(anchor: Vec2(8300, 6500), z: L1, name: "Trapp", usage: .gang),
            RoomAnnotation(anchor: Vec2(12300, 6000), z: L1, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(4000, 4000), z: L2, name: "Kjøkken / stue", usage: .kjokken),
            RoomAnnotation(anchor: Vec2(11700, 6000), z: L2, name: "Sov", usage: .soverom, beds: 2),
            RoomAnnotation(anchor: Vec2(10500, 2000), z: L2, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(12700, 2800), z: L2, name: "Garderobe", usage: .bod),
            RoomAnnotation(anchor: Vec2(9000, 4000), z: L3, name: "TV-stue", usage: .oppholdsrom),
        ]
    }
    model = b.model
    return model
}

let path = args.dropFirst().first.map { URL(fileURLWithPath: $0) }
switch command {
case "house":
    guard let path else { print("missing path"); exit(2) }
    let wrapper = try ModelFile.write(houseModel())
    try wrapper.write(to: path, options: .atomic, originalContentsURL: nil)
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
    guard let path, rest.count >= 3, let dir = ElevationDrawing.Direction(rawValue: rest[1]), let dist = Double(rest[2]) else {
        print("usage: briscadctl section <in.briscad> <out.pdf> <north|south|east|west> <distance-mm>"); exit(2)
    }
    let model = try ModelFile.read(FileWrapper(url: path))
    var options = ElevationDrawing.Options()
    options.projectName = path.deletingPathExtension().lastPathComponent
    let page = ElevationDrawing.section(for: model, direction: dir, at: dist, title: "Snitt (\(dir.title.lowercased()), \(Int(dist)) mm)", options: options)
    try PDFExporter.write([page], to: URL(fileURLWithPath: rest[0]))
    print("wrote \(rest[0])")
case "import-dxf":
    let rest = Array(args.dropFirst(2))
    guard let path, let out = rest.first else { print("usage: briscadctl import-dxf <in.dxf> <out.briscad> [scale]"); exit(2) }
    let scale = rest.count > 1 ? Double(rest[1]) ?? 1 : 1
    let drawing = DXFImporter.parse(try String(contentsOf: path, encoding: .utf8))
    var model = Model()
    var b = TransactionBuilder.standalone(model)
    for e in DXFImporter.entities(for: drawing, scale: scale) { b.insert(e) }
    model = b.model
    try ModelFile.write(model).write(to: URL(fileURLWithPath: out), options: .atomic, originalContentsURL: nil)
    print("imported \(drawing.segments.count) segments on \(drawing.layers.count) layers → \(out)")
case "export":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl export <in.briscad> <out.obj|usdz>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    try MeshExporter.export(model, to: URL(fileURLWithPath: out))
    print("wrote \(out)")
case "report":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl report <in.briscad> <out.pdf>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    let pages = MainActor.assumeIsolated { Reports.compliancePages(model: model, projectName: path.deletingPathExtension().lastPathComponent) }
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
case "cutlist":
    guard let path, let out = args.dropFirst(2).first else { print("usage: briscadctl cutlist <in.briscad> <out.pdf>"); exit(2) }
    let model = try ModelFile.read(FileWrapper(url: path))
    let pages = Reports.cutListPages(model: model, projectName: path.deletingPathExtension().lastPathComponent)
    try PDFExporter.write(pages, to: URL(fileURLWithPath: out))
    print("wrote \(out) (\(pages.count) sider)")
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
