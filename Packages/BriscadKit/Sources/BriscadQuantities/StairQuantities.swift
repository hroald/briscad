import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

public enum StairQuantities {
    public static func bill(for spec: StairSpec, name: String) -> BillOfMaterials {
        let out = StairGenerator.generate(spec)
        let sol = out.solution
        var bom = BillOfMaterials()
        let wood = "Trappetrinn furu/eik limtre"
        let treads = sol.flightSteps.reduce(0, +)
        bom.parts.append(Part(name: "Inntrinn", material: wood, thickness: spec.treadThickness, width: sol.going + spec.nosing, length: spec.width, quantity: treads,
                              notes: "nese \(Int(spec.nosing)) mm", source: name))
        if spec.closedRisers {
            bom.parts.append(Part(name: "Opptrinn", material: "Opptrinn MDF/furu 20 mm", thickness: 20, width: sol.riserHeight - spec.treadThickness, length: spec.width, quantity: sol.risers, source: name))
        }
        for (i, steps) in sol.flightSteps.enumerated() {
            let run = Double(steps) * sol.going
            let rise = Double(steps) * sol.riserHeight
            let length = (Vec2(run, rise)).length + 2 * spec.stringerDepth
            guard spec.stringerStyle != .none else { continue }
            let count = spec.stringerStyle == .centre ? 1 : 2
            let label = spec.stringerStyle == .cut ? "Sagtannvange" : (spec.stringerStyle == .centre ? "Sentralvange" : "Vange")
            bom.parts.append(Part(name: "\(label) løp \(i + 1)", material: "Vange limtre/LVL \(Int(spec.stringerThickness))×\(Int(spec.stringerDepth))", thickness: spec.stringerThickness, width: spec.stringerDepth, length: length, quantity: count,
                                  notes: "\(steps) trinn, stigning \(Int(sol.angleDegrees.rounded()))°", source: name))
        }
        switch spec.kind {
        case .lShapedWinder, .uShapedWinder:
            let turn = spec.kind == .uShapedWinder ? "180°" : "90°"
            bom.parts.append(Part(name: "Svingtrinn", material: wood, thickness: spec.treadThickness, width: spec.width, length: spec.width + 2 * sol.going, quantity: spec.winderCount,
                                  notes: "kappes etter mal, \(spec.winderCount) trinn over \(turn)", source: name))
        case .spiral:
            bom.parts.append(Part(name: "Spindelsøyle", material: "Stålrør Ø\(Int(spec.spiralCoreDiameter))", thickness: spec.spiralCoreDiameter, width: spec.spiralCoreDiameter,
                                  length: spec.totalRise + spec.handrailHeight, quantity: 1, source: name))
        case .lShaped, .uShaped:
            let span = spec.kind == .uShaped ? 2 * spec.width : spec.width
            bom.parts.append(Part(name: "Repos plate", material: "Kryssfiner 22 mm", thickness: 22, width: spec.width, length: span, quantity: 1, isSheet: true, source: name))
            bom.parts.append(Part(name: "Repos ramme", material: "Konstruksjonsvirke C24 48×148", thickness: 48, width: 148, length: span, quantity: 2, source: name))
            bom.parts.append(Part(name: "Repos bjelke", material: "Konstruksjonsvirke C24 48×148", thickness: 48, width: 148, length: spec.width, quantity: Int((span / 600).rounded(.up)) + 1, source: name))
        case .straight:
            break
        }
        let rails = spec.kind == .spiral ? ((spec.handrailLeft || spec.handrailRight) ? 1 : 0) : (spec.handrailLeft ? 1 : 0) + (spec.handrailRight ? 1 : 0)
        if rails > 0 {
            bom.parts.append(Part(name: "Håndløper", material: "Håndløper 40×60 furu/eik", thickness: 40, width: 60, length: out.handrailLength / Double(rails), quantity: rails, source: name))
            if out.postCount > 0 {
                let p = spec.newelPosts ? 90.0 : 40.0
                bom.parts.append(Part(name: spec.newelPosts ? "Hovedstolpe" : "Stolpe", material: "Stolpe \(Int(p))×\(Int(p))", thickness: p, width: p,
                                      length: spec.handrailHeight + 100 + (spec.newelPosts ? 80 : 0), quantity: out.postCount, source: name))
            }
            if out.balusterCount > 0 {
                bom.parts.append(Part(name: "Spiler", material: "Spiler \(Int(spec.balusterWidth))×\(Int(spec.balusterWidth))", thickness: spec.balusterWidth, width: spec.balusterWidth,
                                      length: spec.handrailHeight, quantity: out.balusterCount, notes: "maks \(Int(spec.balusterGap)) mm åpning", source: name))
            }
        }
        bom.items.append(Item(name: "Trappelim / skruer", unit: "sett", quantity: 1, source: name))
        return bom
    }
}
