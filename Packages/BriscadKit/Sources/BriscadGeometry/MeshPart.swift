import BriscadCore

/// One physical piece of a generated object (a slat, a tread, a rail): a run of the mesh's
/// triangles, with the size it is cut to and how its edges are finished.
public struct MeshPart: Sendable, Equatable, Hashable, Codable {
    public var name: String
    public var firstTriangle: Int
    public var triangleCount: Int
    /// Cut size: length along the grain (the long way), width and thickness, mm.
    public var length: Double
    public var width: Double
    public var thickness: Double
    /// Chamfer on the long edges, mm (0: square).
    public var chamfer: Double
    /// Stock it is cut from, e.g. "Eik heltre 32×64".
    public var material: String
    public var note: String

    public init(name: String, firstTriangle: Int, triangleCount: Int, length: Double, width: Double, thickness: Double,
                chamfer: Double = 0, material: String = "", note: String = "") {
        self.name = name
        self.firstTriangle = firstTriangle
        self.triangleCount = triangleCount
        self.length = length
        self.width = width
        self.thickness = thickness
        self.chamfer = chamfer
        self.material = material
        self.note = note
    }

    /// "1834 × 64 × 32" (length × width × thickness), rounded to whole millimetres.
    public var sizeText: String { "\(Int(length.rounded())) × \(Int(width.rounded())) × \(Int(thickness.rounded()))" }
}
