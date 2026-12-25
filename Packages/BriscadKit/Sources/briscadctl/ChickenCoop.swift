import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation

/// A chicken coop for 10–15 hens in the same style as the reference house: standing brown
/// dobbelfals, a 24.73° gable roof with black tiles, black posts, trim and underside, brown
/// verge boards, and the south eave carried out over the run on black columns, as the house carries it over its terrace.
///
/// Frame as the house: x along the ridge, y across it (north up), origin at the south-west
/// outer corner, z = 0 the ground. The hen house (x 0–2400) stands 450 off the ground and the
/// run goes on under it; the run (x 2400–6000) is under the same roof. The only way in for
/// people is through the run: its door in the east gable, then the hen house's own door in
/// the wall between them. Nest boxes on both long sides are emptied from outside. Built of named
/// pieces, so all of it is in the cut list. `house` supplies the plinth's brick texture.
///
/// Climate (forskrift om hold av høns og kalkun § 10: dry, no draughts, air fit for the birds,
/// emergency ventilation; Mattilsynet's advice for hobby hens: insulated in winter): walls of
/// cladding on lying battens on standing ones (so water behind it can run down), 12 mm asphalt
/// board carried down over the floor's joists, 48 mm wool between the studs and 9 mm plywood; 48 mm
/// wool under a ventilated gap in the roof; 98 mm in the floor. Air goes out through the vents
/// to the run and in through a vent with a flap in the north wall, clear of the perches.
func chickenCoopModel(house: Model? = nil) -> Model {
    let L = 6000.0, D = 2400.0, xH = 2400.0, lean = 1000.0     // whole length, width, hen house, lean-to
    let pitch = 24.73394848205586                             // the house's
    let k = tan(pitch * .pi / 180), cosP = cos(pitch * .pi / 180)
    let eave = 2100.0, mid = D / 2, overhang = 300.0, roofT = 60.0
    let c = 20.0                                              // cladding
    let post = 98.0, s = 48.0
    let wb = 12.0, cavity = 46.0, lining = 9.0                // asphalt board; standing + lying battens; plywood inside
    let e = wb + cavity                                       // how far the cladding stands out from the frame
    let lin = c + s + lining                                  // the lining's inner face
    let rafterV = 98 / cosP                                   // rafter depth measured vertically
    let base = 100.0                                          // plinth top
    let floorZ = 616.0, bearerZ = 450.0, cladZ = 430.0, bearerH = 148.0
    func under(_ y: Double) -> Double { eave + min(y, D - y) * k }           // roof underside
    func rafterBottom(_ y: Double) -> Double { under(y) - rafterV }

    /// A vertical sheet with its outline and holes in (u, z): u along y when it stands across x.
    enum Axis { case x, y }
    func sheet(_ axis: Axis, at a: Double, _ t: Double, _ outer: [Vec2], holes: [[Vec2]] = []) -> TriMesh {
        func p(_ q: Vec2) -> Vec3 { axis == .x ? Vec3(a, q.x, q.y) : Vec3(q.x, a, q.y) }
        let plane = Plane(origin: p(outer[0]), normal: axis == .x ? Vec3(1, 0, 0) : Vec3(0, 1, 0))
        return TriMesh.extrude(Polygon2(outer: outer.map { plane.to2D(p($0)) }, holes: holes.map { $0.map { plane.to2D(p($0)) } }).normalized(), on: plane, height: t)
    }
    func rect(_ u0: Double, _ u1: Double, _ z0: Double, _ z1: Double) -> [Vec2] { [Vec2(u0, z0), Vec2(u1, z0), Vec2(u1, z1), Vec2(u0, z1)] }

    /// The section goes in the material's name, so every section is bought and cut on its own.
    /// Blocking is ripped from 48 × 98.
    func timber(_ material: String, _ t: Double, _ w: Double) -> String {
        "\(material) \(Int(t.rounded()))×\(w > 48.5 && w < 98 ? 98 : Int(w.rounded()))"
    }

    /// A straight stick or board as a named piece; its cut size comes from the box.
    func stick(_ m: inout TriMesh, _ name: String, _ x0: Double, _ y0: Double, _ z0: Double, _ x1: Double, _ y1: Double, _ z1: Double,
               _ material: String = "Konstruksjonsvirke C24", _ note: String = "") {
        let d = [x1 - x0, y1 - y0, z1 - z0].sorted()
        let material = material.hasPrefix("Konstruksjonsvirke") ? timber(material, d[0], d[1]) : material
        m.appendPart(TriMesh.box(origin: Vec3(x0, y0, z0), size: Vec3(x1 - x0, y1 - y0, z1 - z0)), name: name,
                     length: d[2], width: d[1], thickness: d[0], material: material, note: note)
    }

    /// Welded mesh filling a convex outline in (u, z). Drawn with 50 mm between the wires; the
    /// real mesh is 13 × 13 (keeps out mink, stoat and rats).
    func netting(_ m: inout TriMesh, _ axis: Axis, at a: Double, _ poly: [Vec2], _ name: String = "Volierenetting", _ material: String = "Sveiset netting 13 × 13 × 1,05 sort, rull 1 m") {
        var net = TriMesh()
        let w = 2.5, step = 50.0
        let us = poly.map(\.x), zs = poly.map(\.y)
        let u0 = us.min()!, u1 = us.max()!, z0 = zs.min()!, z1 = zs.max()!
        /// Where the line "coordinate i = v" crosses the outline.
        func span(_ v: Double, vertical: Bool) -> (Double, Double)? {
            var hits: [Double] = []
            for i in poly.indices {
                let p = poly[i], q = poly[(i + 1) % poly.count]
                let (pa, pb, qa, qb) = vertical ? (p.x, p.y, q.x, q.y) : (p.y, p.x, q.y, q.x)
                if (pa - v) * (qa - v) < 0 { hits.append(pb + (qb - pb) * (v - pa) / (qa - pa)) }
            }
            guard let lo = hits.min(), let hi = hits.max(), hi - lo > 5 else { return nil }
            return (lo, hi)
        }
        func wire(_ ua: Double, _ ub: Double, _ za: Double, _ zb: Double) {
            net.append(axis == .x ? TriMesh.box(origin: Vec3(a, ua, za), size: Vec3(w, ub - ua, zb - za))
                                  : TriMesh.box(origin: Vec3(ua, a, za), size: Vec3(ub - ua, w, zb - za)))
        }
        var u = u0 + step
        while u < u1 - 5 { if let (lo, hi) = span(u, vertical: true) { wire(u, u + w, lo, hi) }; u += step }
        var z = z0 + step
        while z < z1 - 5 { if let (lo, hi) = span(z, vertical: false) { wire(lo, hi, z, z + w) }; z += step }
        m.appendPart(net, name: name, length: max(u1 - u0, z1 - z0), width: min(u1 - u0, z1 - z0), thickness: 1,
                     material: material, note: "festes på innsiden med kramper og klemlist")
    }

    let black = "Konstruksjonsvirke C24 imp., sort"
    var frame = TriMesh()        // black: posts, beams, rafters, rails
    var studs = TriMesh()        // inside the hen house
    var net = TriMesh()
    var clad = TriMesh()
    var trim = TriMesh()         // black: casings, doors, hatch
    var glass = TriMesh()
    var inner = TriMesh()        // floor, nests, perches
    var plinth = TriMesh()

    // Plinth: 120 wide, from 300 below the ground to 100 above, round the whole run.
    let pw = 120.0, xl = xH - c - post                        // xl: the lean-to's west side (2282)
    let ring = [Vec2(0, 0), Vec2(xl, 0), Vec2(xl, -lean), Vec2(L, -lean), Vec2(L, D), Vec2(0, D)]
    let ringIn = [Vec2(pw, pw), Vec2(xl + pw, pw), Vec2(xl + pw, -lean + pw), Vec2(L - pw, -lean + pw), Vec2(L - pw, D - pw), Vec2(pw, D - pw)]
    plinth.append(TriMesh.extrude(Polygon2(outer: ring, holes: [ringIn]).normalized(), on: Plane(origin: Vec3(0, 0, -300), normal: .unitZ), height: 300 + base))

    // Posts 98 × 98 on the plinth.
    let shoe = "på stolpesko, papp mot muren"
    let northBeamZ = 1914.0, southBeamZ = 1864.0, beamTop = 2012.0
    let frontTop = beamTop - lean * k - 9, frontBeamZ = frontTop - 98
    let xs = [c, xl, (xl + L - c - post) / 2, L - c - post]
    for x in xs { stick(&frame, "Stolpe nord", x, D - c - post, base, x + post, D - c, northBeamZ, black, shoe) }
    for x in xs { stick(&frame, "Stolpe sør", x, c, base, x + post, c + post, southBeamZ, black, shoe) }
    for x in xs.dropFirst() { stick(&frame, "Søyle utstikk", x, -lean, base, x + post, -lean + post, frontBeamZ, black, shoe) }
    let ridgeTop = rafterBottom(mid - s / 2), ridgeZ = ridgeTop - 198
    // The posts inside the ring stand on their own footings.
    for (x, y) in [(xs[1], mid), (xs[2], mid), (xs[2], c + post / 2)] {
        plinth.append(TriMesh.box(origin: Vec3(x + post / 2 - 100, y - 100, -300), size: Vec3(200, 200, 300 + base)))
    }
    // The one window: square, high in the west gable under the ridge. Its header carries the
    // ridge beam's end down two studs beside it, and the middle post stops under the sill.
    let win = (mid - 300, mid + 300, ridgeZ - 148 - 610, ridgeZ - 148 - 10)               // y and z
    for x in xs {
        stick(&frame, "Stolpe under mønebjelke", x, mid - post / 2, base, x + post, mid + post / 2, x == c ? win.2 - s : ridgeZ, black, shoe)
    }
    stick(&frame, "Overligger vindu 48×148", c, win.0 - s, ridgeZ - 148, c + s, win.1 + s, ridgeZ, black, "bærer mønebjelken")
    for y in [win.0 - s, win.1] { stick(&frame, "Stender ved vindu 48×98", c, y, bearerZ + bearerH, c + post, y + s, ridgeZ - 148, black, "under overliggeren") }

    // Beams and rafters.
    stick(&frame, "Svill nord 48×98", c, D - c - s, northBeamZ, L - c, D - c, beamTop, black)
    stick(&frame, "Bjelke sør 48×148", c, c, southBeamZ, L - c, c + s, beamTop, black, "skjøtes over stolpe")
    stick(&frame, "Bjelke utstikk 48×98", xl, -lean, frontBeamZ, L - c, -lean + s, frontTop, black)
    stick(&frame, "Mønebjelke 48×198", c, mid - s / 2, ridgeZ, L - c, mid + s / 2, ridgeTop, black, "skjøtes over stolpe")
    func rafter(_ x: Double, from y0: Double, to y1: Double, _ name: String) {
        // y0 the eave end, y1 the ridge.
        let poly = [Vec2(y0, rafterBottom(y0)), Vec2(y1, rafterBottom(y1)), Vec2(y1, under(y1)), Vec2(y0, under(y0))]
        frame.appendPart(sheet(.x, at: x, s, poly), name: name, length: (abs(y1 - y0) / cosP).rounded(.up) + 98 * k, width: 98, thickness: s,
                         material: timber(black, s, 98), note: "loddkapp 24,7° i begge ender, hakk over sviller")
    }
    let extFrom = xH - 300
    let rafters = [c, 600, 1180, 1760, xH - c - s, 2920, 3510, 4100, 4690, 5280, L - c - s]
    // Blocking between the rafters over the run's outer beams: no gap for mink or marten.
    for (a, b) in zip(rafters.dropFirst(4), rafters.dropFirst(5)) {
        stick(&frame, "Kubbing", a + s, D - c - s, beamTop, b, D - c, under(D - c), black, "tetter mellom sperrene")
        stick(&frame, "Kubbing", a + s, -lean, frontTop, b, -lean + s, under(-lean), black, "tetter mellom sperrene")
    }
    stick(&frame, "Kubbing", xl, -lean, frontTop, xH - c - s, -lean + s, under(-lean), black, "tetter mellom sperrene")
    for x in rafters {
        rafter(x, from: D + overhang, to: mid, "Sperre")
        x > extFrom ? rafter(x, from: -lean - overhang, to: mid, "Sperre utstikk") : rafter(x, from: -overhang, to: mid, "Sperre")
    }

    // Hen house floor: bearers between the posts, joists, plywood.
    let bearerNote = "bjelkesko mot stolpene"
    stick(&frame, "Bærer gulv 48×148", c + post, c, bearerZ, xl, c + s, bearerZ + bearerH, black, bearerNote)
    stick(&frame, "Bærer gulv 48×148", c + post, D - c - s, bearerZ, xl, D - c, bearerZ + bearerH, black, bearerNote)
    for x in [c, xH - c - s] {
        stick(&frame, "Bærer gulv 48×148", x, c + post, bearerZ, x + s, mid - post / 2, bearerZ + bearerH, black, bearerNote)
        stick(&frame, "Bærer gulv 48×148", x, mid + post / 2, bearerZ, x + s, D - c - post, bearerZ + bearerH, black, bearerNote)
    }
    for x in [600.0, 1180, 1760] { stick(&frame, "Gulvbjelke 48×148", x, c + s, bearerZ, x + s, D - c - s, bearerZ + bearerH, black, bearerNote) }
    for y in [c, mid] { stick(&inner, "Gulvplate", c, y, bearerZ + bearerH, xH - c, y + mid - c, floorZ, "Kryssfiner 18 mm filmbelagt", "hakk for stolpene, skjøt på kubbing midt i, fuges mot veggene") }
    let joists = [c, 600.0, 1180, 1760, xH - c - s]
    for (a, b) in zip(joists, joists.dropFirst()) { stick(&frame, "Kubbing gulv", a + s, mid - s / 2, bearerZ, b, mid + s / 2, bearerZ + bearerH, black, "under platskjøten") }

    // Rails and netting round the run and under the hen house. Netting 30 in from the outside.
    let n = 34.0, rail = 950.0
    func bay(_ axis: Axis, _ at: Double, _ u0: Double, _ u1: Double, _ z1: Double, middle: Bool, inward: Double = 1) {
        // `at` is the outer face of the posts; `inward` the direction into the run.
        let lo = min(at, at + inward * s), hi = max(at, at + inward * s)
        for z in middle ? [base, rail] : [base] {
            if axis == .x { stick(&frame, "Losholt 48×48", lo, u0, z, hi, u1, z + s, black) } else { stick(&frame, "Losholt 48×48", u0, lo, z, u1, hi, z + s, black) }
        }
        let a = at + inward * n
        if middle { netting(&net, axis, at: a, rect(u0, u1, base + s, rail)); netting(&net, axis, at: a, rect(u0, u1, rail + s, z1)) }
        else { netting(&net, axis, at: a, rect(u0, u1, base + s, z1)) }
    }
    bay(.y, c, c + post, xl, bearerZ - 12, middle: false)                                      // under the hen house
    bay(.y, D - c, c + post, xl, bearerZ - 12, middle: false, inward: -1)
    bay(.x, c, c + post, mid - post / 2, bearerZ - 12, middle: false)
    bay(.x, c, mid + post / 2, D - c - post, bearerZ - 12, middle: false)
    for i in 1...2 {
        bay(.y, D - c, xs[i] + post, xs[i + 1], northBeamZ, middle: true, inward: -1)   // north
        bay(.y, -lean, xs[i] + post, xs[i + 1], frontBeamZ, middle: true)               // front
    }
    // The lean-to's sides: the netting follows the rafters.
    for (x, inward) in [(xl, 1.0), (L - c, -1.0)] {
        let lo = min(x, x + inward * s), u0 = -lean + post, u1 = c
        for z in [base, rail] { stick(&frame, "Losholt 48×48", lo, u0, z, lo + s, u1, z + s, black) }
        netting(&net, .x, at: x + inward * n, rect(u0, u1, base + s, rail))
        netting(&net, .x, at: x + inward * n, [Vec2(u0, rail + s), Vec2(-e, rail + s), Vec2(-e, under(-e)), Vec2(u0, under(u0))])
    }
    // East gable: a door in the south bay, netting that follows the roof in both, as the house's gable glass.
    let e0 = c + post, e1 = mid - post / 2, w0 = mid + post / 2, w1 = D - c - post
    let tie = 1990.0, xE = L - c
    for (a, b) in [(e0, e1), (w0, w1)] {
        stick(&frame, "Losholt 48×48", xE - s, a, tie, xE, b, tie + s, black)
        stick(&frame, "Losholt 48×48", xE - s, a, base, xE, b, base + s, black, a == e0 ? "terskel" : "")
        netting(&net, .x, at: xE - n, [Vec2(a, tie + s), Vec2(b, tie + s), Vec2(b, rafterBottom(b)), Vec2(a, rafterBottom(a))])
    }
    stick(&frame, "Losholt 48×48", xE - s, w0, rail, xE, w1, rail + s, black)
    netting(&net, .x, at: xE - n, rect(w0, w1, base + s, rail))
    netting(&net, .x, at: xE - n, rect(w0, w1, rail + s, tie))
    // The door hangs on the ridge post's side; a jamb leaves a strip of netting beside it.
    let jamb = e1 - 850 - s
    stick(&frame, "Losholt 48×48", xE - s, jamb, base + s, xE, jamb + s, tie, black)
    netting(&net, .x, at: xE - n, rect(e0, jamb, base + s, tie))
    let dy0 = jamb + s + 4, dy1 = e1 - 4, dz0 = base + s + 4, dz1 = tie - 4, stile = 68.0
    for y in [dy0, dy1 - stile] { stick(&trim, "Dør luftegård, sidestykke", xE - 36, y, dz0, xE, y + stile, dz1, "Furu 36 mm, sort") }
    for z in [dz0, rail, dz1 - stile] { stick(&trim, "Dør luftegård, tverrstykke", xE - 36, dy0 + stile, z, xE, dy1 - stile, z + stile, "Furu 36 mm, sort") }
    netting(&net, .x, at: xE - 20, rect(dy0 + stile, dy1 - stile, dz0 + stile, rail), "Netting i dør")
    netting(&net, .x, at: xE - 20, rect(dy0 + stile, dy1 - stile, rail + stile, dz1 - stile), "Netting i dør")
    trim.append(TriMesh.box(origin: Vec3(xE, dy1 - 50, 1000), size: Vec3(30, 16, 140)))

    // Openings in the hen house walls.
    let door = (mid + post / 2 + 4, mid + post / 2 + 754, 640.0, 2040.0)                      // to the run (along y)
    let nest0 = 1180.0, nest1 = 2152.0, ply = 18.0                          // north and south
    let nestHole = (nest0 + ply, nest1 - ply, 687.0, 1060.0), vent = (1000.0, 2200.0, 1800.0, 1900.0)
    let pops = [(190.0, 600.0, floorZ, floorZ + 400), (690.0, 1100.0, floorZ, floorZ + 400)]                                        // to the run
    /// Vents high in the wall to the run, under the rafter.
    func gableVent(_ u0: Double, _ u1: Double, _ z: Double) -> [Vec2] { [Vec2(u0, z), Vec2(u1, z), Vec2(u1, rafterBottom(u1) - 20), Vec2(u0, rafterBottom(u0) - 20)] }
    let gv = [gableVent(400, mid - 79, 1950), gableVent(mid + 79, D - 400, 2105)]

    let boards = "Dobbelfals rettkant 19 × 148 brun"
    func r4(_ t: (Double, Double, Double, Double)) -> [Vec2] { rect(t.0, t.1, t.2, t.3) }
    /// A wall of standing boards, each its own piece: 148 wide covering 128. Where an opening
    /// cuts a board the piece is still listed at full height.
    func cladding(_ axis: Axis, at a: Double, _ u0: Double, _ u1: Double, _ name: String, top: (Double) -> Double, peak: Double? = nil, holes: [[Vec2]]) {
        var outer = [Vec2(u0, cladZ), Vec2(u1, cladZ), Vec2(u1, top(u1))]
        if let peak { outer.append(Vec2(peak, top(peak))) }
        outer.append(Vec2(u0, top(u0)))
        let wall = sheet(axis, at: a, c, outer, holes: holes)
        let n = Int(((u1 - u0) / 128).rounded(.up))
        for i in 0..<n {
            let x0 = u0 + Double(i) * 128, x1 = min(u1, x0 + 128)
            var h = max(top(x0), top(x1)); if let peak, x0 < peak, x1 > peak { h = top(peak) }
            // The first piece carries the wall's surface; the texture draws the boards.
            clad.appendPart(i == 0 ? wall : TriMesh(), name: name, length: ((h - cladZ) / 10).rounded(.up) * 10, width: 148, thickness: 19, material: boards,
                            note: "stående, dekker 128; skrå topp og åpninger kappes på stedet")
        }
    }
    let eastHoles = pops.map(r4) + [r4(door)] + gv
    // Outside the nest boxes the cladding stops at the box; round the window it leaves room for
    // the flashings; on the long sides it stops 20 under the roof, so the cavity and the roof breathe.
    let nestOut = rect(nest0 - 64, nest1 + 64, 626, 1182), clearTop = under(-e) - 20
    cladding(.y, at: -e, -e, xH + e, "Kledningsbord sør", top: { _ in clearTop }, holes: [nestOut])
    cladding(.y, at: D - c + e, -e, xH + e, "Kledningsbord nord", top: { _ in clearTop }, holes: [nestOut, r4(vent)])
    cladding(.x, at: -e, c - e, D - c + e, "Kledningsbord gavl vest", top: under, peak: mid, holes: [rect(win.0, win.1, win.2 - 28, win.3 + 18)])
    cladding(.x, at: xH - c + e, c - e, D - c + e, "Kledningsbord mot luftegård", top: under, peak: mid, holes: eastHoles)

    // Asphalt board from under the floor's joists up to the roof's air gap (55 under the roofing).
    var barrier = TriMesh()
    func board(_ mesh: TriMesh, _ name: String) {
        for i in 0..<2 { barrier.appendPart(i == 0 ? mesh : TriMesh(), name: name, length: 2740, width: 1200, thickness: wb, material: "Asfaltplate vindtett 12 mm", note: "ned over gulvbjelkene, skjøt på stender, tapes rundt åpninger") }
    }
    let wbZ = bearerZ - 12, wbTop = under(c) - 55
    let wbGable = [Vec2(c, wbZ), Vec2(D - c, wbZ), Vec2(D - c, under(c)), Vec2(mid, under(mid)), Vec2(c, under(c))]
    board(sheet(.y, at: c - wb, wb, rect(c - wb, xH - c + wb, wbZ, wbTop), holes: [r4(nestHole)]), "Vindsperre sør")
    board(sheet(.y, at: D - c, wb, rect(c - wb, xH - c + wb, wbZ, wbTop), holes: [r4(nestHole), r4(vent)]), "Vindsperre nord")
    board(sheet(.x, at: c - wb, wb, wbGable, holes: [r4(win)]), "Vindsperre vest")
    board(sheet(.x, at: xH - c, wb, wbGable, holes: eastHoles), "Vindsperre øst")

    // Battens: standing on the studs, lying over them; listed, and drawn where they close the
    // cavity round the openings.
    let batten = "Lekt 23×48 imp."
    for _ in 0..<10 { clad.appendPart(TriMesh(), name: "Sløyfe", length: 1650, width: 48, thickness: 23, material: batten, note: "stående på hver stender; stopper 20 over og under vindu og verpekasse") }
    for _ in 0..<10 { clad.appendPart(TriMesh(), name: "Sløyfe", length: 2200, width: 48, thickness: 23, material: batten, note: "stående, gavler") }
    for _ in 0..<16 { clad.appendPart(TriMesh(), name: "Lekt", length: 2400, width: 48, thickness: 23, material: batten, note: "liggende c/c 600 på sløyfene, kappes ved åpninger") }
    for _ in 0..<12 { clad.appendPart(TriMesh(), name: "Lekt rundt åpninger", length: 2400, width: 48, thickness: 23, material: batten, note: "to lag, tetter hulrommet rundt luker, dør og ventiler") }
    func around(_ h: [Vec2]) -> [Vec2] { [Vec2(h[0].x - 44, h[0].y - 44), Vec2(h[1].x + 44, h[1].y - 44), Vec2(h[2].x + 44, h[2].y + 44), Vec2(h[3].x - 44, h[3].y + 44)] }
    for h in eastHoles { clad.append(sheet(.x, at: xH - c + wb, cavity, around(h), holes: [h])) }
    clad.append(sheet(.y, at: D - c + wb, cavity, around(r4(vent)), holes: [r4(vent)]))

    // Against mice: a perforated strip closing the cavity at the bottom, 6 mm mesh at the eaves
    // and under the whole floor.
    var guardMesh = TriMesh()
    let strip = "Musebånd stål 50 mm", fine = "Musenett 6 × 6 galv., rull 1 m"
    for y in [c - e + c, D - c + wb] { stick(&guardMesh, "Musebånd", c - e + c, y, cladZ + 4, xH + e - c, y + cavity - c, cladZ + 6, strip, "under nederste lekt") }
    for x in [c - e + c, xH - c + wb] { stick(&guardMesh, "Musebånd", x, c - wb, cladZ + 4, x + cavity - c, D - c + wb, cladZ + 6, strip, "under nederste lekt") }
    for y in [c - 6, D - c + 4] { netting(&guardMesh, .y, at: y, rect(c, xH - c, wbTop - 60, under(c) - 2), "Musenett raft", fine) }
    for _ in 0..<3 { guardMesh.appendPart(TriMesh(), name: "Musenett under gulv", length: 2560, width: 1000, thickness: 1, material: fine, note: "mellom gulvbjelkene og bunnplaten, brettes 100 opp bak vindsperren") }

    // Lining: 9 mm plywood inside the studs and under the rafters; listed as plates 1200 wide.
    var walls = TriMesh()
    let linPly = "Kryssfiner 9 mm", linNote = "dampsperre bak, fuges tett mot midd; hull og skråkapp på stedet"
    func line(_ mesh: TriMesh, _ name: String, _ width: Double, _ height: Double) {
        let n = Int((width / 1200).rounded(.up))
        for i in 0..<n { walls.appendPart(i == 0 ? mesh : TriMesh(), name: name, length: height.rounded(.up), width: (width / Double(n)).rounded(.up), thickness: lining, material: linPly, note: linNote) }
    }
    let inGable = [Vec2(c + s, floorZ), Vec2(D - c - s, floorZ), Vec2(D - c - s, rafterBottom(c + s)), Vec2(mid, rafterBottom(mid)), Vec2(c + s, rafterBottom(c + s))]
    let sideTop = rafterBottom(c + s)
    line(sheet(.y, at: c + s, lining, rect(c + s, xH - c - s, floorZ, sideTop), holes: [r4(nestHole)]), "Innerkledning sør", xH - 2 * lin, sideTop - floorZ)
    line(sheet(.y, at: D - lin, lining, rect(c + s, xH - c - s, floorZ, sideTop), holes: [r4(nestHole), r4(vent)]), "Innerkledning nord", xH - 2 * lin, sideTop - floorZ)
    line(sheet(.x, at: c + s, lining, inGable, holes: [r4(win)]), "Innerkledning vest", D - 2 * lin, rafterBottom(mid) - floorZ)
    line(sheet(.x, at: xH - lin, lining, inGable, holes: eastHoles), "Innerkledning øst", D - 2 * lin, rafterBottom(mid) - floorZ)
    for north in [false, true] {
        let a = c + s, b = mid - s / 2
        let ys = [a, b, b, a].map { north ? D - $0 : $0 }
        let zs = [rafterBottom(a) - lining, rafterBottom(b) - lining, rafterBottom(b), rafterBottom(a)]
        line(sheet(.x, at: c + s, xH - 2 * (c + s), zip(ys, zs).map { Vec2($0, $1) }), "Himling", xH - 2 * lin, (b - a) / cosP)
    }
    stick(&walls, "Bunnplate under gulv", c, c, bearerZ - 12, xH - c, mid, bearerZ, "Kryssfiner 12 mm vannfast", "stopper mus, under isolasjonen")
    stick(&walls, "Bunnplate under gulv", c, mid, bearerZ - 12, xH - c, D - c, bearerZ, "Kryssfiner 12 mm vannfast", "stopper mus, under isolasjonen")
    // Insulation, as whole boards with 8 % offcut.
    func insulate(_ name: String, _ area: Double, _ t: Double, _ note: String) {
        for _ in 0..<Int((area * 1.08 / (0.57 * 1.17)).rounded(.up)) {
            walls.appendPart(TriMesh(), name: name, length: 1170, width: 570, thickness: t, material: "Mineralull \(Int(t)) mm", note: note)
        }
    }
    let wallH = (sideTop - floorZ) / 1000, side = (xH - 2 * lin) / 1000
    let wallArea = 4 * side * wallH + side * (rafterBottom(mid) - sideTop) / 1000 - (0.6 * 0.6 + 2 * 0.94 * 0.37 + 0.75 * 1.4 + 2 * 0.41 * 0.4 + 0.54)
    insulate("Isolasjon vegg", wallArea, 48, "mellom stenderne, vindsperre utenpå")
    insulate("Isolasjon tak", side * side / cosP, 48, "mellom sperrene, nederst; 50 luftespalte over")
    insulate("Isolasjon gulv", side * side, 98, "mellom gulvbjelkene")

    // Studs beside the openings, noggings over and under them.
    let wood = "Konstruksjonsvirke C24", f0 = floorZ
    for x in [600.0, nestHole.0 - s, nestHole.1] { stick(&studs, "Stender 48×48", x, c, f0, x + s, c + s, southBeamZ, wood) }
    for z in [1230.0, 1600] {
        stick(&studs, "Losholt 48×48", c + post, c, z, 600, c + s, z + s, wood)
        stick(&studs, "Losholt 48×48", 600 + s, c, z, nestHole.0 - s, c + s, z + s, wood)
    }
    for y in [c, D - c - s] { stick(&studs, "Losholt 48×48", nestHole.0, y, nestHole.2 - s, nestHole.1, y + s, nestHole.2, wood, "under verpekassen") }
    stick(&studs, "Losholt 48×48", nestHole.0, c, nestHole.3, nestHole.1, c + s, nestHole.3 + s, wood)
    for x in [330.0, 770, nestHole.0 - s, nestHole.1] { stick(&studs, "Stender 48×48", x, D - c - s, f0, x + s, D - c, northBeamZ, wood) }
    stick(&studs, "Losholt 48×48", nestHole.0, D - c - s, nestHole.3, nestHole.1, D - c, nestHole.3 + s, wood)
    for (a, b) in [(c + post, win.0 - s), (win.1 + s, D - c - post)] {
        for z in [1230.0, 1830] { stick(&studs, "Losholt 48×48", c, a, z, c + s, b, z + s, wood) }
    }
    for (a, b) in [(win.0, mid - post / 2), (mid + post / 2, win.1)] { stick(&studs, "Losholt 48×48", c, a, 1230, c + s, b, 1230 + s, wood) }
    stick(&studs, "Losholt 48×48", c, win.0, win.2 - s, c + s, win.1, win.2, wood, "under vinduet")
    for y in [pops[0].0 - s, pops[0].1, pops[1].0 - s, pops[1].1, door.1] { stick(&studs, "Stender 48×48", xH - c - s, y, f0, xH - c, y + s, rafterBottom(min(y, D - y - s)), wood, "skråkapp mot sperren") }
    for pop in pops { stick(&studs, "Losholt 48×48", xH - c - s, pop.0, pop.3, xH - c, pop.1, pop.3 + s, wood) }
    stick(&studs, "Losholt 48×48", xH - c - s, mid + post / 2, door.3, xH - c, door.1, door.3 + s, wood)

    // One square window, a standard 6×6: black, proud of the cladding, its lining reaching the
    // plywood inside.
    trim.appendPart(sheet(.x, at: -e - 10, lin + e + 10, r4(win), holes: [rect(win.0 + 45, win.1 - 45, win.2 + 45, win.3 - 45)]), name: "Vindu 6×6 m/ karm", length: 600, width: 600, thickness: 110,
                    material: "Standardvindu 6×6, isolerglass, sort", note: "kjøpes ferdig, foring til 9 mm plate")
    glass.append(sheet(.x, at: 5, 24, rect(win.0 + 45, win.1 - 45, win.2 + 45, win.3 - 45)))
    // Flashings under (1:5) and over the window, from the asphalt board out past the cladding.
    var steel = TriMesh()
    let flash = "Stålbeslag 0,6 mm, sort"
    func across(_ pts: [(Double, Double)]) -> TriMesh { sheet(.y, at: win.0, win.1 - win.0, pts.map { Vec2($0.0, $0.1) }) }
    steel.appendPart(across([(c - wb, win.2 - 2), (-e - 30, win.2 - 21.2), (-e - 30, win.2 - 38), (-e - 28, win.2 - 38), (-e - 28, win.2 - 23), (c - wb, win.2 - 4)]), name: "Vannbrettbeslag", length: 600, width: 160, thickness: 1, material: flash, note: "fall 1:5, oppkant bak karmen, 12 klaring til kledningen under")
    steel.appendPart(across([(c - wb, win.3 + 60), (c - wb - 2, win.3 + 60), (c - wb - 2, win.3 + 14), (-e - 20, win.3 + 3), (-e - 20, win.3 + 1), (c - wb, win.3 + 12)]), name: "Beslag over vindu", length: 600, width: 170, thickness: 1, material: flash, note: "oppkant bak vindsperren")
    // The cleaning door (black, as the house's front door), and the hens' hatch, drawn open.
    stick(&trim, "Dør hønsehus", xH + e - 44, door.0 + 4, door.2 + 4, xH + e + 10, door.1 - 4, door.3 - 4, "Isolert dørblad: 12 finer + 30 XPS + 12 finer, sort", "tettelist rundt, hengsles mot nord, slår ut i luftegården, to skåter")
    trim.append(TriMesh.box(origin: Vec3(xH + e + 10, door.0 + 50, 1150), size: Vec3(30, 16, 140)))
    // A step in the run, half way up to the floor.
    let stepZ = 325.0
    stick(&inner, "Trappetrinn", xH + e + 15, door.0, stepZ - 28, xH + e + 295, door.1, stepZ, "Terrassebord 28 mm", "to bord i bredden")
    for y in [door.0 + 20, door.1 - 48] { stick(&inner, "Trappetrinn vange", xH + e + 15, y, 15, xH + e + 295, y + 28, stepZ - 28, "Terrassebord 28 mm") }
    let xr = xH + e                                                                       // the cladding's face
    for pop in pops {
        stick(&trim, "Luke", xr + 2, pop.0 - 15, pop.3 + 12, xr + 14, pop.1 + 15, pop.3 + 432, "Kryssfiner 12 mm, sort", "heves i spor, tegnet åpen; plass til automatisk lukeåpner")
        for y in [pop.0 - 41, pop.1 + 15] { stick(&trim, "Styrelist luke", xr, y, pop.2, xr + 21, y + 26, pop.3 + 440, "Furu 21 mm, sort", "fals 13 × 13 for luken") }
    }
    // The north vent's flap, hinged under it on the inside, drawn open.
    stick(&inner, "Luftespjeld", vent.0 - 10, D - lin - 12, vent.2 - 125, vent.1 + 10, D - lin, vent.2 - 5, "Kryssfiner 12 mm", "hengsles i underkant, stilles med kjetting; lukkes når det blåser")

    // The vents to the run: the southern has a flap inside, drawn open, that always leaves the
    // top 80 free; the northern, over the door, is closed with a loose plate in winter.
    let flapH = gv[0].map { $0.y - 1950 }
    inner.appendPart(sheet(.x, at: xH - lin - 12, 12, [Vec2(gv[0][0].x, 1945), Vec2(gv[0][1].x, 1945), Vec2(gv[0][1].x, 1945 - flapH[2] + 80), Vec2(gv[0][0].x, 1945 - flapH[3] + 80)]), name: "Spjeld mot luftegård", length: gv[0][1].x - gv[0][0].x, width: flapH[2] - 80, thickness: 12,
                     material: "Kryssfiner 12 mm", note: "hengsles i underkant, stilles med kjetting; de øverste 80 er alltid åpne")
    inner.appendPart(TriMesh(), name: "Vinterplate over dør", length: gv[1][1].x - gv[1][0].x + 40, width: gv[1][3].y - gv[1][0].y + 20, thickness: 12, material: "Kryssfiner 12 mm", note: "løs, vridere; brukes i kulde, ikke tegnet")

    // Netting in the vents.
    netting(&net, .y, at: D - c + e - 3, r4(vent), "Netting i lufteåpning")
    for v in gv { netting(&net, .x, at: xH - c + e - 3, v, "Netting i lufteåpning") }

    // Three roll-away nests hung on each long wall. The floor falls 8° outwards, so an egg rolls
    // off the mat, under the back board and into a tray that runs the whole width, out of the
    // hens' reach. The tray has its own lid; the roof over the nests is fixed.
    let nestD = 340.0, nd = 480.0, finer = "Kryssfiner bjørk 18 mm", blackPly = "Kryssfiner 18 mm, sort"
    let fall = tan(8 * Double.pi / 180), gap = 65.0
    let cell = (nest1 - nest0 - 4 * ply) / 3, wide = nestHole.1 - nestHole.0
    /// The floor's top and the roof's underside, `d` out from the wall's outer face.
    func nestFloor(_ d: Double) -> Double { 704 - d * fall }
    func nestRoof(_ d: Double) -> Double { 1090 - d * 0.314 }
    // Insulated all round: 50 mm XPS outside the inner box, under the floor, in front, in the
    // roof and in the lid. The box is fixed to the asphalt board and the studs, not the cladding.
    let xpsT = 50.0, thin = 9.0, d0 = -(cavity + c), din = -(lin + e)           // d0: the asphalt board's face; din: the lining's
    let df = nd + thin + xpsT, out0 = nest0 - xpsT - thin, out1 = nest1 + xpsT + thin
    let under0 = ply + xpsT, lidT = thin + xpsT + ply
    let thinPly = "Kryssfiner 9 mm", thinBlack = "Kryssfiner 9 mm, sort"
    var mats = TriMesh(), xps = TriMesh()
    for north in [true, false] {
        /// y at `d` out from the wall's outer face.
        func out(_ d: Double) -> Double { north ? D + e + d : -e - d }
        func profile(_ x: Double, _ t: Double, _ pts: [(Double, Double)]) -> TriMesh { sheet(.x, at: x, t, pts.map { Vec2(out($0.0), $0.1) }) }
        func box(_ m: inout TriMesh, _ name: String, _ x0: Double, _ d0: Double, _ z0: Double, _ x1: Double, _ d1: Double, _ z1: Double, _ material: String, _ note: String = "") {
            stick(&m, name, x0, min(out(d0), out(d1)), z0, x1, max(out(d0), out(d1)), z1, material, note)
        }
        /// A layer following the floor (or the roof), between two heights over it.
        func layer(_ x0: Double, _ x1: Double, _ a: Double, _ b: Double, _ lo: Double, _ hi: Double, _ f: (Double) -> Double) -> TriMesh {
            profile(x0, x1 - x0, [(a, f(a) + lo), (b, f(b) + lo), (b, f(b) + hi), (a, f(a) + hi)])
        }
        let side = [(d0, 627.0), (0.0, 627.0), (0.0, 470.0), (60.0, 470.0), (df, 548.0), (df, nestRoof(df)), (d0, nestRoof(d0))]
        for x in [nest0, nest1 - ply] {
            inner.appendPart(profile(x, ply, side), name: "Verpekasse side", length: 640, width: df - d0, thickness: ply, material: finer, note: "går ned som knekt, skrus i stenderne")
        }
        for (x, o) in [(nest0 - xpsT, out0), (nest1, out1 - thin)] {
            xps.append(profile(x, xpsT, side))
            trim.appendPart(profile(o, thin, side), name: "Verpekasse ytterside", length: 640, width: df - d0, thickness: thin, material: thinBlack, note: "utenpå 50 XPS")
        }
        inner.appendPart(layer(nestHole.0, nestHole.1, din, nd, -ply, 0, nestFloor), name: "Verpekasse bunn",
                         length: wide, width: ((nd - din) / cos(8 * .pi / 180)).rounded(.up), thickness: ply, material: finer, note: "fall 8° utover, glatt overside")
        xps.append(layer(nestHole.0, nestHole.1, d0, nd, -under0, -ply, nestFloor))
        trim.appendPart(layer(nestHole.0, nestHole.1, d0, df, -under0 - thin, -under0, nestFloor), name: "Verpekasse underplate", length: wide, width: 612, thickness: thin, material: thinBlack, note: "under 50 XPS")
        for i in 1...2 {
            inner.appendPart(profile(nest0 + Double(i) * (cell + ply), ply, [(din, nestFloor(din)), (nestD, nestFloor(nestD)), (nestD, nestRoof(nestD)), (d0, nestRoof(d0)), (d0, 1060), (din, 1060)]), name: "Verpekasse skille",
                             length: nestD - din, width: 400, thickness: ply, material: finer, note: "skrå under- og overkant")
        }
        for i in 0..<3 {
            let x = nest0 + ply + Double(i) * (cell + ply)
            mats.appendPart(layer(x + 3, x + cell - 3, din, nestD - 10, 0, 12, nestFloor), name: "Rullematte",
                            length: (nestD - 10 - din + 5).rounded(), width: cell - 6, thickness: 12, material: "Verpematte / kunstgress 12 mm", note: "løs, tas ut og spyles")
        }
        box(&inner, "Verpekasse bakplate", nestHole.0, nestD, nestFloor(nestD) + gap, nestHole.1, nestD + ply, nestRoof(nestD + ply), finer, "65 åpning under for eggene")
        box(&inner, "Verpekasse terskel", nestHole.0 - 30, din - 18, nestHole.2 - 20, nestHole.1 + 30, din, nestFloor(din) + 60, finer, "overkant avrundes")
        box(&mats, "Skumlist", nestHole.0, nd - 12, nestFloor(nd) + 2, nestHole.1, nd, nestFloor(nd) + 42, "Skumgummi 12 mm", "tar imot eggene")
        let frontZ = nestFloor(nd) - under0
        box(&inner, "Verpekasse front", nestHole.0, nd, frontZ, nestHole.1, nd + thin, nestRoof(nd + thin), thinPly, "innenfor 50 XPS")
        xps.append(TriMesh.box(origin: Vec3(nestHole.0, min(out(nd + thin), out(df)), frontZ), size: Vec3(wide, xpsT, nestRoof(df) - frontZ)))
        let cz0 = 540.0, cz1 = nestRoof(df + c) - 2
        for i in 0..<9 {
            let front = i == 0 ? TriMesh.box(origin: Vec3(out0, min(out(df), out(df + c)), cz0), size: Vec3(out1 - out0, c, cz1 - cz0)) : TriMesh()
            clad.appendPart(front, name: "Kledningsbord verpekasse", length: (cz1 - cz0).rounded(.up), width: 148, thickness: 19, material: boards, note: "stående, dekker 128")
        }
        // Roof and lid: 9 plywood, 50 XPS inside a frame, 18 plywood carried out past the box.
        func roofPanel(_ name: String, _ a: Double, _ b: Double, _ lap: Double, _ note: String) {
            var top = layer(out0 - 20, out1 + 20, max(a, 0), b + lap, lidT - ply, lidT, nestRoof)
            if a < 0 { top.append(layer(out0, out1, a, 0, lidT - ply, lidT, nestRoof)) }
            let w = (b + lap - a) / cos(atan(0.314))
            trim.appendPart(top, name: name, length: out1 - out0 + 40, width: w.rounded(.up), thickness: ply, material: blackPly, note: note)
            inner.appendPart(layer(out0 + 21, out1 - 21, a, b, 0, thin, nestRoof), name: name + ", underplate", length: out1 - out0 - 42, width: ((b - a) / cos(atan(0.314))).rounded(.up), thickness: thin, material: thinPly)
            xps.append(layer(out0 + 21, out1 - 21, a, b, thin, thin + xpsT, nestRoof))
            for x in [out0, out1 - 21] {
                trim.appendPart(layer(x, x + 21, a, b, 0, thin + xpsT, nestRoof), name: name + ", kantlist", length: ((b - a) / cos(atan(0.314))).rounded(.up), width: 59, thickness: 21, material: "Furu 21 mm, sort")
            }
        }
        roofPanel("Verpekasse tak", d0, nestD + 6, 0, "skrus fast")
        roofPanel("Egglokk", nestD + 10, df, 45, "hengsles i overkant mot taket med gummiduk over skjøten, tettelist rundt, haspe med karabin")
        trim.appendPart(layer(out0, out1, df, df + 21, 0, thin + xpsT, nestRoof), name: "Egglokk, kantlist", length: out1 - out0, width: 59, thickness: 21, material: "Furu 21 mm, sort")
        // The Z flashing: up behind the asphalt board, out through the cavity, down on the fixed roof.
        func rt(_ d: Double) -> Double { nestRoof(d) + lidT }
        let back = d0 - wb
        steel.appendPart(profile(out0, out1 - out0, [(back, rt(back)), (90, rt(90)), (90, rt(90) + 2), (back + 2, rt(back + 2) + 2), (back + 2, rt(back) + 120), (back, rt(back) + 120)]), name: "Z-beslag over verpekasse", length: out1 - out0, width: 300, thickness: 1,
                         material: flash, note: "oppkant bak vindsperren, 10 klaring til kledningen, endene brettes opp")
    }
    let xpsArea = 2 * (2 * 0.62 * 0.45 + 0.94 * 0.55 + 0.94 * 0.37 + 1.05 * 0.66)
    for _ in 0..<Int((xpsArea * 1.15 / (0.585 * 1.185)).rounded(.up)) { xps.appendPart(TriMesh(), name: "Isolasjon verpekasser", length: 1185, width: 585, thickness: xpsT, material: "XPS 50 mm", note: "helt dekket av finer, hønene hakker i den") }

    // Perches, both at the same height, over a droppings board; above the nests.
    for x in [330.0, 680] { stick(&inner, "Vagle 48×48", x, lin, 1168, x + s, D - lin, 1216, "Furu", "overkant avrundes r10, løs i knekter") }
    stick(&inner, "Gjødselbrett", c + post + 10, lin, 1000, 870, D - lin, 1000 + ply, "Kryssfiner 18 mm filmbelagt", "på knekter, tas ut gjennom døren")

    // One ramp for the hens, 34°, as wide as both hatches: seven boards on two bearers, with
    // cleats across; and a dust bath under the lean-to.
    let rx1 = xr + 900, rz0 = 600.0, slope = rz0 / (rx1 - xr), rl = (Vec2(rx1 - xr, rz0)).length
    let rw = 7 * 120.0 + 6 * 5, ry = (pops[0].0 + pops[1].1 - rw) / 2
    for i in 0..<7 {
        inner.appendPart(sheet(.y, at: ry + Double(i) * 125, 120, [Vec2(xr, rz0 - 26), Vec2(rx1 - 39, 0), Vec2(rx1, 0), Vec2(xr, rz0)]), name: "Rampebord", length: rl.rounded(), width: 120, thickness: 21, material: "Terrassebord 21 mm", note: "5 mellom bordene")
    }
    for y in [ry + 100, ry + rw - 148] {
        inner.appendPart(sheet(.y, at: y, 48, [Vec2(xr, rz0 - 84), Vec2(rx1 - 126, 0), Vec2(rx1 - 39, 0), Vec2(xr, rz0 - 26)]), name: "Rampevange", length: 1010, width: 48, thickness: 48, material: timber(black, 48, 48), note: "skråkapp i begge ender")
    }
    for i in 1...6 {
        let x = xr + Double(i) * 130, z = rz0 - (x - xr) * slope
        stick(&inner, "Trinnlist", x, ry, z - 5, x + 20, ry + rw, z + 15, "Terrassebord 21 mm", "20 × 20")
    }
    let bx0 = 4300.0, bx1 = 5500.0, by0 = -840.0, by1 = -40.0
    for y in [by0, by1 - 21] { stick(&inner, "Støvbad side", bx0, y, 15, bx1, y + 21, 215, "Terrassebord 21 mm") }
    for x in [bx0, bx1 - 21] { stick(&inner, "Støvbad side", x, by0 + 21, 15, x + 21, by1 - 21, 215, "Terrassebord 21 mm") }

    // Ground: grass, and earth in the run.
    var ground = TriMesh.box(origin: Vec3(-1800, -2800, -60), size: Vec3(L + 3600, D + 4600, 60))
    ground.append(TriMesh.extrude(Polygon2(outer: ringIn), on: Plane(origin: .zero, normal: .unitZ), height: 15), slot: 1)
    ground.append(TriMesh.box(origin: Vec3(bx0 + 21, by0 + 21, 15), size: Vec3(bx1 - bx0 - 42, by1 - by0 - 42, 130)), slot: 2)

    var b = TransactionBuilder.standalone(Model())
    // The plinth's brick, from the house's file when it is given.
    var brick = "concrete"
    if let house, let wall = house.allEntities.first(where: { $0.name == "Grunnmur sør" }), let id = wall.materials[0],
       let m = house.settings.customMaterials.first(where: { $0.id == id }), let file = m.imageAsset, let data = house.assets[file] {
        b.setAsset(file, data)
        b.modifySettings { $0.customMaterials.append(m) }
        brick = id
    }
    let g = b.insert(Entity(name: "Hønsehus", content: .group))
    func add(_ name: String, _ mesh: TriMesh, _ materials: [Int: String]) {
        var e = Entity(name: name, content: .mesh(mesh)); e.materials = materials
        b.insert(e, parent: g)
    }
    // Given from the cladding's faces, so the downpipes stand clear of them.
    let roof = RoofSpec(origin: Vec2(-e, -e), size: Vec2(L + 2 * e, D + 2 * e), eaveHeight: eave - e * k, pitch: pitch, overhang: overhang - e, thickness: roofT,
                        eaveExtension: .init(side: 0, from: extFrom + e, to: L + overhang + e, extra: lean),
                        rainwater: .init(downpipeBottomZ: 150, gutterWidth: 75, downpipeSize: 50, columnLine: lean - post / 2 - e, columnPositions: xs.dropFirst().map { $0 + post / 2 + e }, columnSize: post),
                        vergeBoardDepth: 30)
    var tak = Entity(name: "Tak hønsehus", content: .parametric(.roof(roof))); tak.materials = [1: "paint-black", 3: "trim-brown"]
    b.insert(tak, parent: g)
    add("Kledning", clad, [0: "dobbelfals-brun"])
    add("Vindsperre", barrier, [0: "soil"])
    add("Musesikring", guardMesh, [0: "steel-black"])
    add("Beslag", steel, [0: "steel-black"])
    add("Isolasjon verpekasser", xps, [0: "concrete"])
    add("Bæring", frame, [0: "paint-black"])
    add("Stendere hønsehus", studs, [0: "pine"])
    add("Dører, luke og karmer", trim, [0: "paint-black"])
    add("Ruter", glass, [0: "glass"])
    add("Netting", net, [0: "steel-black"])
    add("Innerkledning og isolasjon", walls, [0: "birch"])
    add("Innredning", inner, [0: "birch"])
    add("Rullematter", mats, [0: "textile-olive"])
    add("Grunnmur hønsehus", plinth, [0: brick])
    var terrain = Entity(name: "Terreng", content: .mesh(ground)); terrain.materials = [0: "grass", 1: "soil", 2: "gravel"]
    b.insert(terrain)
    b.modifySettings { $0.levels = [Level(name: "Bakke", elevation: 0, height: 2400)] }
    return b.model
}
