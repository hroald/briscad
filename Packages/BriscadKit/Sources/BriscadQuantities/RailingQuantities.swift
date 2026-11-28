import BriscadCore
import BriscadGeometry
import BriscadParametric
import Foundation

public enum RailingQuantities {
    public static func bill(for spec: RailingSpec, name: String) -> BillOfMaterials {
        let out = RailingGenerator.generate(spec)
        var bom = BillOfMaterials()
        let post = Int(spec.postSize)
        if spec.infill == .slatWall {
            bom.parts.append(Part(name: "Spile", material: "Eik heltre 32×64", thickness: 32, width: 64, length: spec.height, quantity: out.balusters,
                                  notes: "70 mm mellomrom", source: name))
            bom.parts.append(Part(name: "Festelist topp og bunn", material: "Eik heltre 22×64", thickness: 22, width: 64, length: spec.length, quantity: 2, source: name))
            return bom
        }
        if spec.infill == .framelessGlass {
            for p in out.glassPanels {
                bom.items.append(Item(name: "Laminert herdet glass 17,5 mm \(Int(p.width))×\(Int(p.height))", unit: "stk", quantity: 1, source: name))
            }
            bom.items.append(Item(name: "Bunnprofil for rammeløst glass", unit: "m", quantity: (spec.length / 100).rounded(.up) / 10, source: name))
            return bom
        }
        bom.parts.append(Part(name: "Rekkverksstolpe", material: "Stolpe \(post)×\(post) furu/eik", thickness: spec.postSize, width: spec.postSize,
                              length: spec.height - spec.railDepth + 300, quantity: out.posts, notes: "inkl. 300 mm innfesting", source: name))
        for i in 0..<max(0, spec.path.count - 1) {
            let len = spec.path[i].distance(to: spec.path[i + 1])
            bom.parts.append(Part(name: "Håndlist", material: "Håndlist \(Int(spec.railDepth))×\(Int(spec.railWidth))", thickness: spec.railDepth, width: spec.railWidth,
                                  length: len + spec.postSize, quantity: 1, source: name))
            if spec.infill == .balusters {
                bom.parts.append(Part(name: "Bunnlist", material: "Bunnlist 45×\(Int(spec.balusterWidth))", thickness: 45, width: spec.balusterWidth, length: len, quantity: 1, source: name))
            }
        }
        switch spec.infill {
        case .balusters:
            bom.parts.append(Part(name: "Spile", material: "Spiler \(Int(spec.balusterWidth))×\(Int(spec.balusterWidth))", thickness: spec.balusterWidth, width: spec.balusterWidth,
                                  length: spec.height - spec.railDepth - 95, quantity: out.balusters, notes: "maks \(Int(spec.balusterGap)) mm åpning", source: name))
        case .horizontalBars:
            bom.parts.append(Part(name: "Liggende stag", material: "Stag \(Int(spec.balusterWidth))×\(Int(spec.balusterWidth))", thickness: spec.balusterWidth, width: spec.balusterWidth,
                                  length: spec.postSpacing, quantity: out.balusters, source: name))
        case .framelessGlass, .slatWall:
            break
        case .glass:
            for p in out.glassPanels {
                bom.items.append(Item(name: "Herdet/laminert glass 10 mm \(Int(p.width))×\(Int(p.height))", unit: "stk", quantity: 1, source: name))
            }
            bom.items.append(Item(name: "Glassholdere", unit: "stk", quantity: Double(out.glassPanels.count * 4), source: name))
        }
        bom.items.append(Item(name: "Stolpesko / skruer", unit: "stk", quantity: Double(out.posts), source: name))
        return bom
    }
}

public enum SkirtingQuantities {
    public static func bill(for spec: SkirtingSpec, name: String) -> BillOfMaterials {
        var bom = BillOfMaterials()
        for (a, b) in spec.runs {
            bom.parts.append(Part(name: "Gulvlist", material: spec.material, thickness: spec.thickness, width: spec.height, length: a.distance(to: b) + 10,
                                  quantity: 1, notes: "gjæring i hjørner", source: name))
        }
        bom.items.append(Item(name: "Dykkert / listelim", unit: "pk", quantity: max(1, (spec.length / 10_000).rounded(.up)), source: name))
        return bom
    }
}
