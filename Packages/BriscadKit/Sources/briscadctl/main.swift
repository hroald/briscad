import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Headless helper: fixtures, inspection, later rule checks and cut lists from the terminal.
///
///   briscadctl sample <path.briscad>   write a sample document
///   briscadctl house <path.briscad>    write the three-storey reference house
///   briscadctl info <path.briscad>     print entity tree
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

/// Reference house: a three-storey detached house, 13.8 × 8.0 m, read off 1:100 plans
/// and section. Ground floor 2.40 m + 0.30 m slab, second floor 2.30 m + 0.15 m slab,
/// loft with 1.56 m knee walls under a 30° roof. All dimensions in mm.
func houseModel() -> Model {
    var model = Model()
    var b = TransactionBuilder.standalone(model)

    let L1 = 0.0, L2 = 2700.0, L3 = 5150.0
    let W = 13800.0, D = 8000.0, T = 250.0   // outer width, depth, exterior wall thickness
    let c = T / 2
    // Exterior centreline, counter-clockwise from the front-left corner:
    // segment 0 = front (south, left→right), 1 = right, 2 = back (right→left), 3 = left (top→bottom).
    let outline = [Vec2(c, c), Vec2(W - c, c), Vec2(W - c, D - c), Vec2(c, D - c)]
    let inner = (lo: T, hiX: W - T, hiY: D - T)   // inner faces: 250 … 13550 / 250 … 7750

    func wall(_ name: String, _ pts: [Vec2], closed: Bool = false, t: Double = 100, h: Double, z: Double,
              exterior: Bool = false, openings: [WallOpening] = []) {
        var spec = WallSpec(points: pts, closed: closed, thickness: t, height: h, baseZ: z, isExterior: exterior)
        spec.openings = openings
        b.insert(Entity(name: name, content: .parametric(.wall(spec))))
    }
    // Interior partitions overlap 50 mm into the walls they meet so the room graph closes.
    let o = 50.0

    // ---- 1. etasje (z = 0, rooms 2400 high) ----
    wall("Yttervegg 1. etg", outline, closed: true, t: T, h: 2400, z: L1, exterior: true, openings: [
        .door(segment: 0, offset: 325, width: 1000, height: 2100),                     // inngangsdør, ytter gang
        .window(segment: 0, offset: 2275, width: 800, height: 1200, sill: 900),        // sov 1
        .window(segment: 0, offset: 6005, width: 800, height: 1200, sill: 900),        // sov 2
        .window(segment: 0, offset: 7905, width: 800, height: 1200, sill: 900),        // stue
        .door(segment: 0, offset: 8955, width: 1000, height: 2100),                    // terrassedør stue
        .window(segment: 0, offset: 11205, width: 800, height: 1200, sill: 900),       // fremtidig sov
        .window(segment: 1, offset: 1375, width: 1000, height: 1200, sill: 900),       // fremtidig sov, østvegg
        .window(segment: 1, offset: 6375, width: 800, height: 800, sill: 1300),        // bad, østvegg
        .window(segment: 2, offset: 1075, width: 800, height: 800, sill: 1300),        // bad, nordvegg
        .window(segment: 2, offset: 11375, width: 800, height: 1000, sill: 1100),      // vask/teknisk
        .window(segment: 3, offset: 5275, width: 1200, height: 1200, sill: 900),       // ytter gang, vestvegg
    ])
    // Wall between the front rooms and the hall, with a door into each room.
    wall("Innervegg gang 1. etg", [Vec2(inner.lo - o, 4000), Vec2(inner.hiX + o, 4000)], h: 2400, z: L1, openings: [
        .door(segment: 0, offset: 600, width: 800), .door(segment: 0, offset: 2100, width: 800),
        .door(segment: 0, offset: 5300, width: 800), .door(segment: 0, offset: 7800, width: 1000),
        .door(segment: 0, offset: 11300, width: 800),
    ])
    for (i, x) in [1840.0, 4530, 7140, 10940].enumerated() {
        wall("Skillevegg \(i + 1) 1. etg", [Vec2(x, inner.lo - o), Vec2(x, 4000 + o)], h: 2400, z: L1)
    }
    wall("Innervegg vask/tek", [Vec2(inner.lo - o, 5400), Vec2(6800 + o, 5400)], h: 2400, z: L1,
         openings: [.door(segment: 0, offset: 1800, width: 800)])
    wall("Trappevegg vest", [Vec2(6800, 5400 - o), Vec2(6800, inner.hiY + o)], h: 2400, z: L1)
    wall("Trappevegg øst", [Vec2(9800, 5400 - o), Vec2(9800, inner.hiY + o)], h: 2400, z: L1)
    wall("Badvegg 1. etg", [Vec2(10930, 4000 - o), Vec2(10930, inner.hiY + o)], h: 2400, z: L1,
         openings: [.door(segment: 0, offset: 500, width: 800)])

    // ---- 2. etasje (z = 2700, rooms 2300 high) ----
    wall("Yttervegg 2. etg", outline, closed: true, t: T, h: 2300, z: L2, exterior: true, openings: [
        .window(segment: 0, offset: 2025, width: 2300, height: 2100, sill: 100),       // stue, store vinduer
        .window(segment: 0, offset: 5675, width: 1300, height: 2100, sill: 100),
        .door(segment: 0, offset: 7175, width: 1000, height: 2100),                    // terrassedør
        .window(segment: 0, offset: 10275, width: 800, height: 800, sill: 1300),       // bad
        .window(segment: 0, offset: 12175, width: 800, height: 800, sill: 1300),       // gard/bad
        .window(segment: 1, offset: 4675, width: 1000, height: 1200, sill: 900),       // sov, østvegg
        .window(segment: 2, offset: 975, width: 1200, height: 1200, sill: 900),        // sov, nordvegg
        .window(segment: 2, offset: 10175, width: 2000, height: 1000, sill: 1100),     // kjøkken
        .door(segment: 3, offset: 975, width: 1000, height: 2100),                     // kjøkkendør vest
        .window(segment: 3, offset: 2825, width: 2300, height: 2100, sill: 100),       // stue, vestvegg
        .window(segment: 3, offset: 5325, width: 2300, height: 2100, sill: 100),
    ])
    wall("Innervegg sov/bad 2. etg", [Vec2(9800, inner.lo - o), Vec2(9800, inner.hiY + o)], h: 2300, z: L2, openings: [
        .door(segment: 0, offset: 2800, width: 900),   // bad
        .door(segment: 0, offset: 3900, width: 900),   // sov
    ])
    wall("Innervegg sov 2. etg", [Vec2(9800 - o, 4000), Vec2(inner.hiX + o, 4000)], h: 2300, z: L2,
         openings: [.door(segment: 0, offset: 1900, width: 800)])   // garderobe fra sov
    wall("Garderobevegg vest", [Vec2(11650, 1600 - o), Vec2(11650, 4000 + o)], h: 2300, z: L2)
    wall("Garderobevegg sør", [Vec2(11650 - o, 1600), Vec2(inner.hiX + o, 1600)], h: 2300, z: L2)

    // ---- 3. etasje / hems (z = 5150, knee walls 1560 under a 30° roof) ----
    wall("Yttervegg 3. etg", outline, closed: true, t: T, h: 1560, z: L3, exterior: true, openings: [
        .window(segment: 1, offset: 1975, width: 1000, height: 1000, sill: 400),
        .window(segment: 1, offset: 3075, width: 1000, height: 1000, sill: 400),
        .window(segment: 1, offset: 4175, width: 1000, height: 1000, sill: 400),
        .window(segment: 3, offset: 2825, width: 2300, height: 1300, sill: 100),
        .window(segment: 3, offset: 5325, width: 2300, height: 1300, sill: 100),
    ])

    // Kitchen run along the back wall of the second floor.
    let kitchen = b.insert(Entity(name: "Kjøkken", transform: .translation(Vec3(400, inner.hiY - 600, L2)), content: .group))
    var x = 0.0
    for (i, w) in [600.0, 600, 800, 400, 600, 600].enumerated() {
        b.insert(Entity(name: "Benkeskap \(i + 1)", transform: .translation(Vec3(x, 0, 150)),
                        content: .box(size: Vec3(w, 580, 720))), parent: kitchen)
        x += w
    }
    b.insert(Entity(name: "Benkeplate", transform: .translation(Vec3(-20, 0, 870)), content: .box(size: Vec3(x + 40, 620, 30))), parent: kitchen)
    b.insert(Entity(name: "Sokkel", transform: .translation(Vec3(0, 60, 0)), content: .box(size: Vec3(x, 520, 150))), parent: kitchen)

    b.modifySettings { s in
        s.levels = [
            Level(name: "1. etasje", elevation: L1, height: L2 - L1),
            Level(name: "2. etasje", elevation: L2, height: L3 - L2),
            Level(name: "3. etasje (hems)", elevation: L3, height: 1560),
        ]
        s.rooms = [
            RoomAnnotation(anchor: Vec2(1000, 2000), z: L1, name: "Ytter gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(3000, 2000), z: L1, name: "Sov 1", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(5800, 2000), z: L1, name: "Sov 2", usage: .soverom, beds: 1),
            RoomAnnotation(anchor: Vec2(9000, 2000), z: L1, name: "Stue", usage: .oppholdsrom),
            RoomAnnotation(anchor: Vec2(12200, 2000), z: L1, name: "Fremtidig sov", usage: .soverom, beds: 2),
            RoomAnnotation(anchor: Vec2(5000, 4700), z: L1, name: "Gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(3000, 6500), z: L1, name: "Vask / teknisk", usage: .vaskerom),
            RoomAnnotation(anchor: Vec2(8300, 6500), z: L1, name: "Trapp", usage: .gang),
            RoomAnnotation(anchor: Vec2(12200, 6000), z: L1, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(4000, 4000), z: L2, name: "Kjøkken / stue", usage: .kjokken),
            RoomAnnotation(anchor: Vec2(11700, 6000), z: L2, name: "Sov", usage: .soverom, beds: 2),
            RoomAnnotation(anchor: Vec2(10700, 2000), z: L2, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(12600, 2800), z: L2, name: "Garderobe", usage: .bod),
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
case "sample":
    guard let path else { print("missing path"); exit(2) }
    let wrapper = try ModelFile.write(sampleModel())
    try wrapper.write(to: path, options: .atomic, originalContentsURL: nil)
    print("wrote \(path.path)")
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
