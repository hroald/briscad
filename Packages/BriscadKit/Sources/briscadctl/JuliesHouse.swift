import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// A slab whose top face follows `top` (planar over the polygon), `thickness` thick measured
/// vertically. `plan` is convex and counter-clockwise.
func slopedSlab(_ plan: [Vec2], top: (Vec2) -> Double, thickness: Double, topSlot: UInt8 = 0, otherSlot: UInt8 = 1) -> TriMesh {
    var m = TriMesh()
    let t = plan.map { Vec3($0.x, $0.y, top($0)) }
    let b = t.map { Vec3($0.x, $0.y, $0.z - thickness) }
    func face(_ pts: [Vec3], _ slot: UInt8) {
        var piece = TriMesh()
        let n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized
        piece.positions = pts
        piece.normals = Array(repeating: n, count: pts.count)
        for i in 1..<(pts.count - 1) { piece.indices += [0, UInt32(i), UInt32(i + 1)] }
        m.append(piece, slot: slot)
    }
    face(t, topSlot)
    face(b.reversed(), otherSlot)
    for i in plan.indices {
        let j = (i + 1) % plan.count
        face([b[i], b[j], t[j], t[i]], otherSlot)
    }
    return m
}

/// Julie's house as it stands today, transcribed from her Rhino model: the layers for the
/// unchanged parts and the parts that are to be demolished together make up the existing
/// house. Entries marked ANTATT (assumed) are not in her model: doors (her plans are drawn
/// without them), the stair and the chimney's height.
///
/// Frame: x along the north facade (15.2° north of east on the map), y across it, origin at
/// the main volume's south-west outer corner; z = 0 is the finished floor of the 1st floor.
/// Main volume 8045 × 10308 outside (walls 260); the extension (tilbygg) east of it,
/// x 8045–12682, y 5837–10308 (walls 240), its upper floor cantilevered over the entry
/// platform. The 1st floor of the main volume belongs to the other unit (14 B) and is not
/// part of the model beyond its outer walls.
func juliesHouseModel() -> Model {
    var b = TransactionBuilder.standalone(Model())

    let L1 = 0.0, L2 = 2833.0            // floors (measured: deck 330, ceiling 2503 on the 1st floor)
    let ceil1 = 2503.0
    let ceil2 = 5247.0                   // flat ceiling on the 2nd floor (2414 above the floor, measured)
    let W = 8045.0, D = 10308.0          // main volume, outer faces
    let T = 260.0, c = T / 2
    let xE = 12682.0, yS = 5837.0        // extension: east gable and south face
    let T2 = 240.0, c2 = T2 / 2
    let xDoorWall = 11446.0              // 1st floor of the extension ends at the entry wall (150)
    let k = tan(25 * Double.pi / 180)    // roof pitch 25°
    let o = 50.0                         // partitions overlap into the walls they meet

    // Roof: 232 thick (vertical), 400 overhang at eaves and gables. Underside at the main
    // walls' outer faces 4778.5, ridge (top) 6887; the extension's ridge (top) 5932.
    let roofT = 232.0
    let mainEaveUnder = 4592.0 + 400 * k
    /// Underside of the sloped ceilings: from the knee (4900, measured 2067 over the floor)
    /// at the walls' inner faces up to the flat ceiling, 780 in (measured).
    let km = (ceil2 - 4900) / 780
    func mainCeiling(_ x: Double) -> Double { min(ceil2, 4900 + (x - T) * km, 4900 + (W - T - x) * km) }
    let extKnee = 4769.0                 // roof underside at the extension's inner faces
    func extCeiling(_ y: Double) -> Double { min(ceil2, extKnee + (y - (yS + T2)) * k, extKnee + (D - T2 - y) * k) }

    func wall(_ name: String, _ pts: [Vec2], closed: Bool = false, t: Double = 100, h: Double, z: Double,
              exterior: Bool = false, openings: [WallOpening] = [], gables: [Int: WallSpec.Gable] = [:]) {
        var spec = WallSpec(points: pts, closed: closed, thickness: t, height: h, baseZ: z, isExterior: exterior)
        spec.openings = openings
        spec.gables = gables
        var e = Entity(name: name, content: .parametric(.wall(spec)))
        // Photos 2026: ochre standing cladding, white windows, doors and trim.
        if exterior { e.materials = [1: "cladding-yellow", 2: "cladding-yellow", 4: "front-white", 5: "paint-white"] }
        if name.hasPrefix("Vegg hovedvolum/tilbygg") { e.materials = [2: "cladding-yellow"] }   // its north end is on the facade
        b.insert(e)
    }
    /// A partition whose top runs from `ha` to `hb` (above `z`): where it meets a sloped ceiling.
    func slopedWall(_ name: String, _ a: Vec2, _ bb: Vec2, t: Double, ha: Double, hb: Double, z: Double) {
        let len = (bb - a).length
        wall(name, [a, bb], t: t, h: min(ha, hb), z: z,
             gables: abs(ha - hb) < 1 ? [:] : [0: .init(ridgeOffset: ha > hb ? 0 : len, ridgeHeight: max(ha, hb))])
    }
    func win(_ seg: Int, _ offset: Double, w: Double, h: Double, sill: Double) -> WallOpening {
        WallOpening(kind: .window, segment: seg, offset: offset, width: w, height: h, sill: sill)
    }
    func door(_ seg: Int, _ offset: Double, w: Double, h: Double = 2040, hinge: WallOpening.Hinge = .left) -> WallOpening {
        WallOpening(kind: .door, segment: seg, offset: offset, width: w, height: h, sill: 0, hinge: hinge)
    }

    // ---- Outer walls ----
    // Main volume: one wall round the outside and, separately, the stretch the extension
    // leans on (x 7785–8045, y 5837–10308), so the extension's rooms get plaster, not cladding.
    // Counter-clockwise (cladding on the right-hand side): north, west, south, east up to the extension.
    let mainOuter = [Vec2(W - c, D - c), Vec2(c, D - c), Vec2(c, c), Vec2(W - c, c), Vec2(W - c, yS)]
    let h1 = ceil1 - L1
    wall("Yttervegg 1. etg hovedvolum (14 B)", mainOuter, t: T, h: h1, z: L1, exterior: true)
    wall("Vegg hovedvolum/tilbygg 1. etg", [Vec2(W - c, yS), Vec2(W - c, D)], t: T, h: h1, z: L1)
    // Extension, 1st floor: south and north walls up to the entry wall; WC window V07.
    wall("Yttervegg 1. etg tilbygg sør", [Vec2(W, yS + c2), Vec2(xDoorWall, yS + c2)], t: T2, h: h1, z: L1, exterior: true,
         openings: [win(0, 8974 - W, w: 1146, h: 547, sill: 1454)])                       // V07, WC
    wall("Yttervegg 1. etg tilbygg nord", [Vec2(xDoorWall, D - c2), Vec2(W, D - c2)], t: T2, h: h1, z: L1, exterior: true)
    // Entry wall (vindfang) under the cantilever: a white door with a sidelight each side
    // (photo), centred under V01. Sizes ANTATT.
    let doorFrom = (yS + D) / 2 - 450 - yS
    wall("Dørvegg/vindfang 1. etg", [Vec2(xDoorWall + 75, yS), Vec2(xDoorWall + 75, D)], t: 150, h: L2 - L1, z: L1, exterior: true, openings: [
        door(0, doorFrom, w: 900, h: 2100),
        win(0, doorFrom - 60 - 350, w: 350, h: 1200, sill: 900),
        win(0, doorFrom + 900 + 60, w: 350, h: 1200, sill: 900),
    ])

    // 2nd floor. Walls up to 4920, inside the roof slab (underside 4778.5 outside, 4900
    // inside); the gables up to just under the ridge's roofing.
    let h2 = 4920 - L2
    let mainRidgeOffset = W / 2 - c
    wall("Yttervegg 2. etg hovedvolum", mainOuter, t: T, h: h2, z: L2, exterior: true, openings: [
        win(3, (3828 - 600 - 1449) - c, w: 1449, h: 1146, sill: 719),                   // V09, soverom sør: Plan2medmål, ~600 from the partition to the next bedroom (size, UK ANTATT as V08)
        win(3, 4203 - c, w: 1449, h: 1146, sill: 719),                                  // V08, soverom mot tilbygg (UK and height ANTATT)
        win(2, 1247 - c, w: 1449, h: 1146, sill: 719),                                  // V05, south gable
        {   // SD1, sliding door to the west veranda
            var d = WallOpening(kind: .door, segment: 1, offset: (D - c) - 3759, width: 2448, height: 1969, sill: 0, mullions: [1224])
            d.glazed = true
            return d
        }(),
        win(1, (D - c) - 6728, w: 1450, h: 1146, sill: 719),                            // V04
        win(1, (D - c) - 9343, w: 1451, h: 1146, sill: 719),                            // V03
    ], gables: [
        0: .init(ridgeOffset: mainRidgeOffset, ridgeHeight: 6797 - L2),
        2: .init(ridgeOffset: mainRidgeOffset, ridgeHeight: 6797 - L2),
    ])
    wall("Vegg hovedvolum/tilbygg 2. etg", [Vec2(W - c, yS), Vec2(W - c, D)], t: T, h: h2, z: L2, openings: [
        door(0, 7700 - yS, w: 800),                                                     // soverom i tilbygg, from the gang (ANTATT)
        WallOpening(kind: .opening, segment: 0, offset: 8918 - yS, width: 1150, height: 2100, sill: 0),   // stair arrives in the trapperom
    ])
    // Extension, 2nd floor: top 4800, in the roof slab (underside 4657 outside, 4769 inside);
    // the east gable up to 5800 under the ridge. V01 in the gable, V02 north.
    let extOuter = [Vec2(W, yS + c2), Vec2(xE - c2, yS + c2), Vec2(xE - c2, D - c2), Vec2(W, D - c2)]
    wall("Yttervegg 2. etg tilbygg", extOuter, t: T2, h: 4800 - L2, z: L2, exterior: true, openings: [
        win(1, 7495 - (yS + c2), w: 1146, h: 1147, sill: 790),                          // V01
        win(2, (xE - c2) - 12094, w: 1145, h: 545, sill: 1307),                         // V02
    ], gables: [1: .init(ridgeOffset: (yS + D) / 2 - (yS + c2), ridgeHeight: 5800 - L2)])

    // ---- 1st floor partitions (the extension: entry and WC) ----
    wall("WC-vegg", [Vec2(W - o, 7449), Vec2(9345, 7449), Vec2(9345, 7167), Vec2(10229, 7167)], t: 100, h: h1, z: L1,
         openings: [door(2, 105, w: 700, h: 2040)])                                     // ANTATT
    wall("WC endevegg (177)", [Vec2(10317.5, yS + T2 - o), Vec2(10317.5, 7217)], t: 177, h: h1, z: L1)

    // ---- 2nd floor partitions (measured 27.09; up to the flat ceiling) ----
    let hi = ceil2 - L2
    let xCut = 7500.0          // east of here the partitions follow the sloped ceiling down to the wall
    func toEastWall(_ name: String, y: Double, from x0: Double, t: Double, openings: [WallOpening] = []) {
        wall(name, [Vec2(x0, y), Vec2(xCut, y)], t: t, h: hi, z: L2, openings: openings)
        slopedWall(name + ", mot skråhimling", Vec2(xCut, y), Vec2(W - T + o, y), t: t,
                   ha: mainCeiling(xCut) - L2, hb: mainCeiling(W - T + o) - L2, z: L2)
    }
    wall("Vegg stue/soverom (120)", [Vec2(5400, T - o), Vec2(5400, 7249)], t: 120, h: hi, z: L2,
         openings: [door(0, (3828 - 830 - 714) - (T - o), w: 714)])                      // soverom sør, from the stue: 0.714, ca. 0.83 from the partition (Plan2medmål)
    toEastWall("Vegg soverom/soverom (100)", y: 3878, from: 5400, t: 100)
    toEastWall("VT2 soverom/gang (250)", y: 7249, from: 5279, t: 250,
               openings: [door(0, 6430 - 5279, w: 747, h: 2040)])                       // D-P2-SOV, measured
    toEastWall("Vegg gang/ekstragang og trapperom (91)", y: 8872.5, from: 5757, t: 91, openings: [
        door(0, 5880 - 5757, w: 700),                                                   // ekstragang (ANTATT)
        door(0, 6780 - 5757, w: 700),                                                   // trapperom (ANTATT)
    ])
    wall("Vegg ekstragang/trapperom (90)", [Vec2(6697, 8872.5), Vec2(6697, D - T + o)], t: 90, h: hi, z: L2)
    wall("Badvegg mot kjøkken (100)", [Vec2(4008, 8404), Vec2(4008, D - T + o)], t: 100, h: hi, z: L2)
    wall("Badvegg mot ekstragang (100)", [Vec2(5757, 8404), Vec2(5757, D - T + o)], t: 100, h: hi, z: L2)
    wall("VT1 bad/gang (160)", [Vec2(3958, 8404), Vec2(5807, 8404)], t: 160, h: hi, z: L2,
         openings: [door(0, 4900 - 3958, w: 700)])                                      // bad (ANTATT)
    wall("Trapperomsvegg i tilbygg (91)", [Vec2(W, 8872.5), Vec2(10439, 8872.5)], t: 91, h: hi, z: L2)
    wall("Trapperom endevegg (90)", [Vec2(10394, 8827), Vec2(10394, 9500)], t: 90, h: hi, z: L2)
    slopedWall("Trapperom endevegg (90), mot skråhimling", Vec2(10394, 9500), Vec2(10394, D - T2 + o), t: 90,
               ha: extCeiling(9500) - L2, hb: extCeiling(D - T2 + o) - L2, z: L2)

    // ---- Floors ----
    var deck1 = Entity(name: "Dekke over krypkjeller (bjelkelag 340)", content: .parametric(.slab(SlabSpec(
        outline: [Vec2(0, 0), Vec2(W, 0), Vec2(W, yS), Vec2(xDoorWall + 150, yS), Vec2(xDoorWall + 150, D), Vec2(0, D)],
        thickness: 340, topZ: L1, construction: .joists))))
    deck1.materials = [2: "paint-white"]          // white plinth (photos)
    b.insert(deck1)
    var deck2 = Entity(name: "Dekke 2. etg (330)", content: .parametric(.slab(SlabSpec(
        outline: [Vec2(0, 0), Vec2(W, 0), Vec2(W, yS), Vec2(xE, yS), Vec2(xE, D), Vec2(0, D)],
        holes: [[Vec2(W, 8918), Vec2(10349, 8918), Vec2(10349, D - T2), Vec2(W, D - T2)]],   // the stair
        thickness: L2 - ceil1, topZ: L2, construction: .joists))))
    deck2.materials = [2: "cladding-yellow"]      // the cladding runs past the floor
    b.insert(deck2)
    // Entry platform under the cantilever (terrace boards at −50, measured).
    var platform = Entity(name: "Platting", transform: .translation(Vec3(xDoorWall + 150, yS, -98)),
                          content: .box(size: Vec3(xE - xDoorWall - 150, D - yS, 48)))
    platform.materials = [0: "laminate-grey"]
    b.insert(platform)

    // ---- Stair (ANTATT: position from the plans, the rest assumed) ----
    // Straight, up from the entry westwards along the extension's north wall to the
    // trapperom: 15 risers of 188.9, going 200.
    var stair = Entity(name: "Trapp 1.–2. etg (antatt)", content: .parametric(.stair(StairSpec(
        kind: .straight, origin: Vec2(W + 14 * 200, D - T2), direction: .pi, baseZ: L1, totalRise: L2 - L1,
        width: 1150, riserCount: 15, going: 200, handrailLeft: true, handrailRight: true, balusters: true, wallRight: true))))
    stair.materials = [0: "front-oak", 1: "front-oak", 2: "front-oak"]   // oak veneer: treads, risers and stringers, handrails (owner)
    b.insert(stair)

    // ---- Ceilings on the 2nd floor: sloped from the knee, flat at 2414 ----
    let lining = 20.0
    let xa = T + (ceil2 - 4900) / km, xb = W - T - (ceil2 - 4900) / km
    // Change (owner, 2026-12-01): over the stue/kjøkken the flat ceiling and the attic floor
    // above it are removed (tag Rives) and the ceiling follows the roof up to the ridge on a
    // new ridge beam (tag Nytt). The other rooms keep their ceilings.
    let rives = Tag(name: "Rives", visible: false), nytt = Tag(name: "Nytt")
    // Stue/kjøkken: x 260–5340 (to the wall to the bedrooms), y 260–8324 (to the bath wall,
    // VT1), and the kitchen's north end x 260–3958 up to the north wall.
    let xLiving = 5340.0, yBath = 8324.0, xKitchen = 3958.0
    func ceilingPiece(_ name: String, _ plans: [[Vec2]], top: @escaping (Vec2) -> Double, tag: Tag? = nil) {
        var m = TriMesh()
        for plan in plans { m.append(slopedSlab(plan, top: top, thickness: lining, topSlot: 1, otherSlot: 0)) }
        var e = Entity(name: name, content: .mesh(m))
        e.materials = [0: "plaster-white", 1: "plaster-white"]
        e.tag = tag?.id
        b.insert(e)
    }
    func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [Vec2] { [Vec2(x0, y0), Vec2(x1, y0), Vec2(x1, y1), Vec2(x0, y1)] }
    // Kept: the bedrooms', gang's, bath's and stair room's ceilings (flat, and the east slope).
    ceilingPiece("Himling 2. etg hovedvolum (soverom, gang, bad)", [
        rect(xLiving, T, xb, D - T), rect(xb, T, W - T, D - T), rect(xKitchen, yBath, xLiving, D - T),
    ], top: { mainCeiling($0.x) + lining })
    // Removed: the stue/kjøkken's sloped strip at the west wall and its flat ceiling…
    ceilingPiece("Himling stue/kjøkken, skrå og flat (rives)", [
        rect(T, T, xa, D - T), rect(xa, T, xLiving, yBath), rect(xa, yBath, xKitchen, D - T),
    ], top: { mainCeiling($0.x) + lining }, tag: rives)
    // …and the attic floor (ceiling joists 48 × 148) on top of it, as far as the roof allows.
    var attic = Entity(name: "Loftsbjelkelag over stue/kjøkken (rives)", content: .parametric(.slab(SlabSpec(
        outline: [Vec2(1400, T), Vec2(xLiving, T), Vec2(xLiving, yBath), Vec2(xKitchen, yBath), Vec2(xKitchen, D - T), Vec2(1400, D - T)],
        thickness: 148, topZ: ceil2 + lining + 148, construction: .joists))))
    attic.tag = rives.id
    b.insert(attic)
    // New: plasterboard on the rafters' underside, both slopes up to the ridge (x 4022.5).
    let xRidge = W / 2
    func roofUnderside(_ x: Double) -> Double { mainEaveUnder + min(x, W - x) * k }
    ceilingPiece("Himling stue/kjøkken, skrå til møne (ny)", [
        rect(T, T, xRidge, yBath), rect(xRidge, T, xLiving, yBath), rect(T, yBath, xKitchen, D - T),
    ], top: { roofUnderside($0.x) }, tag: nytt)
    // Ridge beam carrying the rafters now that the joists no longer tie them: glulam from
    // gable to gable, its top at the roof's underside at the ridge. Size ANTATT from a rough
    // check (snow load Oslo, span 10.3 m, L/300): to be designed by the structural engineer.
    let beamW = 215.0, beamH = 630.0
    var ridgeBeam = Entity(name: "Mønebjelke limtre GL30c 215×630 (ny, må prosjekteres)",
                           transform: .translation(Vec3(xRidge - beamW / 2, 0, roofUnderside(xRidge) - beamH)),
                           content: .box(size: Vec3(beamW, D, beamH)))
    ridgeBeam.materials = [0: "front-oak"]           // oak veneer (owner)
    ridgeBeam.tag = nytt.id
    b.insert(ridgeBeam)
    // Infill above the existing walls round the stue (new), from the old ceiling up to the
    // roof, so the vault stays closed to the attics over the other rooms; under the beam
    // they stop at its underside.
    let beamUnder = roofUnderside(xRidge) - beamH
    func infill(_ name: String, _ a: Vec2, _ bb: Vec2, t: Double, ha: Double, hb: Double) {
        let len = (bb - a).length
        var spec = WallSpec(points: [a, bb], thickness: t, height: min(ha, hb), baseZ: ceil2)
        if abs(ha - hb) > 1 { spec.gables = [0: .init(ridgeOffset: ha > hb ? 0 : len, ridgeHeight: max(ha, hb))] }
        var e = Entity(name: name, content: .parametric(.wall(spec)))
        e.tag = nytt.id
        b.insert(e)
    }
    infill("Vegg stue/soverom og gang over gammel himling (ny)", Vec2(5400, T - o), Vec2(5400, 8404), t: 120,
           ha: roofUnderside(xLiving) - ceil2, hb: roofUnderside(xLiving) - ceil2)
    let xBeamE = xRidge + beamW / 2
    infill("Vegg bad/stue over gammel himling, under bjelken (ny)", Vec2(xKitchen, 8404), Vec2(xBeamE, 8404), t: 160,
           ha: beamUnder - ceil2, hb: beamUnder - ceil2)
    infill("Vegg bad/stue over gammel himling (ny)", Vec2(xBeamE, 8404), Vec2(5400, 8404), t: 160,
           ha: roofUnderside(xBeamE) - ceil2, hb: roofUnderside(5400) - ceil2)
    infill("Vegg bad/kjøkken over gammel himling, under bjelken (ny)", Vec2(4008, 8404), Vec2(4008, D - T + o), t: 100,
           ha: beamUnder - ceil2, hb: beamUnder - ceil2)

    let ya = yS + T2 + (ceil2 - extKnee) / k, yb = D - T2 - (ceil2 - extKnee) / k
    var extCeil = TriMesh()
    for plan in [[Vec2(W, yS + T2), Vec2(xE - T2, yS + T2), Vec2(xE - T2, ya), Vec2(W, ya)],
                 [Vec2(W, ya), Vec2(xE - T2, ya), Vec2(xE - T2, yb), Vec2(W, yb)],
                 [Vec2(W, yb), Vec2(xE - T2, yb), Vec2(xE - T2, D - T2), Vec2(W, D - T2)]] {
        extCeil.append(slopedSlab(plan, top: { extCeiling($0.y) + lining }, thickness: lining, topSlot: 1, otherSlot: 0))
    }
    var extCeilEntity = Entity(name: "Himling 2. etg tilbygg", content: .mesh(extCeil))
    extCeilEntity.materials = [0: "plaster-white", 1: "plaster-white"]
    b.insert(extCeilEntity)

    // ---- Roofs ----
    // Main roof: the east eave stops at the wall line where the extension's roof runs into
    // it (Rhino: cut between y 5697 and 10447).
    var mainRoof = Entity(name: "Tak hovedvolum", content: .parametric(.roof(RoofSpec(
        origin: Vec2(0, 0), size: Vec2(W, D), ridgeAlongX: false, eaveHeight: mainEaveUnder, baseZ: 0, pitch: 25,
        overhang: 400, thickness: roofT, eaveExtension: .init(side: 1, from: 5697, to: 10447, extra: -400),
        vergeBoardDepth: 150))))
    mainRoof.materials = [0: "roof-tiles-red", 1: "paint-white", 3: "paint-white", 4: "paint-white"]
    b.insert(mainRoof)
    // The extension's roof: ridge along x (top 5932), eaves 400 out (top 4703), running into
    // the main roof's east slope in two valleys that meet its ridge at x 6070, as in the Rhino model.
    var extRoof = Entity(name: "Tak tilbygg", content: .parametric(.roof(RoofSpec(
        origin: Vec2(W, yS), size: Vec2(xE - W, D - yS), ridgeAlongX: true, eaveHeight: 4471 + 400 * k, baseZ: 0, pitch: 25,
        overhang: 400, thickness: roofT, vergeBoardDepth: 150,
        abutment: .init(eaveAt: 400, eaveTopHeight: 4592 + roofT, pitch: 25)))))
    extRoof.materials = [0: "roof-tiles-red", 1: "paint-white", 3: "paint-white", 4: "paint-white"]
    b.insert(extRoof)

    // Chimney: 0.9 × 0.9 from the owner's sketch; its height ANTATT.
    var chimney = Entity(name: "Pipe (antatt høyde)", transform: .translation(Vec3(4449, 3788, L1)), content: .box(size: Vec3(891, 900, 7300)))
    chimney.materials = [0: "plaster-grey"]
    b.insert(chimney)

    b.modifySettings { s in
        s.northAngle = -15.2 * .pi / 180
        s.tags = [rives, nytt]
        s.levels = [
            Level(name: "1. etasje", elevation: L1, height: L2 - L1),
            Level(name: "2. etasje", elevation: L2, height: 6887 - L2),
        ]
        s.rooms = [
            RoomAnnotation(anchor: Vec2(4000, 5000), z: L1, name: "14 B (inngår ikke)", usage: .annet),
            RoomAnnotation(anchor: Vec2(10900, 7800), z: L1, name: "Entré", usage: .gang),
            RoomAnnotation(anchor: Vec2(9300, 6600), z: L1, name: "WC", usage: .wc),
            RoomAnnotation(anchor: Vec2(2600, 5200), z: L2, name: "Stue/kjøkken", usage: .oppholdsrom),
            RoomAnnotation(anchor: Vec2(6600, 2000), z: L2, name: "Soverom sør", usage: .soverom),
            RoomAnnotation(anchor: Vec2(6600, 5500), z: L2, name: "Soverom", usage: .soverom),
            RoomAnnotation(anchor: Vec2(6700, 8078), z: L2, name: "Gang", usage: .gang),
            RoomAnnotation(anchor: Vec2(4880, 9268), z: L2, name: "Bad", usage: .bad),
            RoomAnnotation(anchor: Vec2(6200, 9488), z: L2, name: "Ekstragang", usage: .gang),
            RoomAnnotation(anchor: Vec2(7200, 9488), z: L2, name: "Trapperom", usage: .gang),
            RoomAnnotation(anchor: Vec2(10600, 7408), z: L2, name: "Soverom tilbygg", usage: .soverom),
            RoomAnnotation(anchor: Vec2(9300, 9488), z: L2, name: "Trapp", usage: .gang),
        ]
    }
    // Floor finishes: oak parquet in the dry rooms, tiles in the bath and WC (not in 14 B).
    let parquet = MaterialLibrary.builtIn.first { $0.id == "oak-floor" }!
    let tiles = MaterialLibrary.builtIn.first { $0.id == "tiles-grey" }!
    for room in b.model.settings.rooms where room.name != "14 B (inngår ikke)" && room.name != "Trapp" {
        let wet = room.usage == .bad || room.usage == .wc
        _ = FloorFinish.apply(wet ? tiles : parquet, at: room.anchor, z: room.z, into: &b)
    }
    return b.model
}
