import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation
import Testing

@Suite struct SubsetTests {
    /// Exporting a selection keeps the selected group with everything in it, and the groups
    /// above it (so its placement holds), and drops the rest.
    @Test func subsetKeepsTheSelectionItsContentsAndItsParents() {
        var b = TransactionBuilder.standalone(Model())
        let outer = b.insert(Entity(name: "Bad", transform: .translation(Vec3(1000, 0, 0)), content: .group))
        let tray = b.insert(Entity(name: "Brett E", content: .group), parent: outer)
        let part = b.insert(Entity(name: "Midtfelt", content: .group), parent: tray)
        let other = b.insert(Entity(name: "Brett A", content: .group), parent: outer)
        let elsewhere = b.insert(Entity(name: "Gulv", content: .group))
        let m = b.model.subset(keeping: [tray])
        let names = Set(m.allEntities.map(\.name))
        #expect(names == ["Bad", "Brett E", "Midtfelt"])
        #expect(m[other] == nil && m[elsewhere] == nil)
        #expect(m[outer]?.children == [tray])
        #expect(m.worldTransform(of: part) == b.model.worldTransform(of: part))
    }
}
