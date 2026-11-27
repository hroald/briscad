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
            bom.parts.append(Part(name: "Vange løp \(i + 1)", material: "Vange limtre/LVL \(Int(spec.stringerThickness))×\(Int(spec.stringerDepth))", thickness: spec.stringerThickness, width: spec.stringerDepth, length: length, quantity: 2,
                                  notes: "\(steps) trinn, stigning \(Int(sol.angleDegrees.rounded()))°", source: name))
        }
        if spec.kind == .lShapedWinder {
            bom.parts.append(Part(name: "Svingtrinn (trapes)", material: wood, thickness: spec.treadThickness, width: spec.width, length: spec.width + 2 * sol.going, quantity: 3,
                                  notes: "kappes etter mal, 3 trinn over 90°", source: name))
        } else if spec.kind != .straight {
            let span = spec.kind == .uShaped ? 2 * spec.width : spec.width
            bom.parts.append(Part(name: "Repos plate", material: "Kryssfiner 22 mm", thickness: 22, width: spec.width, length: span, quantity: 1, isSheet: true, source: name))
            bom.parts.append(Part(name: "Repos ramme", material: "Konstruksjonsvirke C24 48×148", thickness: 48, width: 148, length: span, quantity: 2, source: name))
            bom.parts.append(Part(name: "Repos bjelke", material: "Konstruksjonsvirke C24 48×148", thickness: 48, width: 148, length: spec.width, quantity: Int((span / 600).rounded(.up)) + 1, source: name))
        }
        let rails = (spec.handrailLeft ? 1 : 0) + (spec.handrailRight ? 1 : 0)
        if rails > 0 {
            bom.parts.append(Part(name: "Håndløper", material: "Håndløper 40×60 furu/eik", thickness: 40, width: 60, length: out.handrailLength / Double(rails), quantity: rails, source: name))
            let posts = rails * 2 * sol.flightSteps.count
            bom.parts.append(Part(name: "Stolpe", material: "Stolpe 40×40", thickness: 40, width: 40, length: spec.handrailHeight + 100, quantity: posts, source: name))
            // Balusters at ≤ 100 mm gaps (TEK17 § 12-15), 25 mm wide.
            let balusters = Int((out.handrailLength / Double(rails) / 125).rounded(.up)) * rails
            bom.parts.append(Part(name: "Spiler", material: "Spiler 25×25", thickness: 25, width: 25, length: spec.handrailHeight, quantity: balusters,
                                  notes: "maks 100 mm åpning", source: name))
        }
        bom.items.append(Item(name: "Trappelim / skruer", unit: "sett", quantity: 1, source: name))
        return bom
    }
}
