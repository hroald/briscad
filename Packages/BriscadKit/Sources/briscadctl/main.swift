import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// Headless helper: fixtures, inspection, later rule checks and cut lists from the terminal.
///
///   briscadctl sample <path.briscad>   write a sample document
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

let path = args.dropFirst().first.map { URL(fileURLWithPath: $0) }
switch command {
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
