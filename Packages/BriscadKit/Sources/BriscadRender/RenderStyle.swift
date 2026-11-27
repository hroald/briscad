import simd

/// Colours and sizes for the viewport. Values are linear RGBA.
public struct RenderStyle: Sendable, Equatable {
    public var background = SIMD4<Float>(0.94, 0.95, 0.97, 1)
    public var faceFront = SIMD4<Float>(0.92, 0.92, 0.90, 1)
    public var faceBack = SIMD4<Float>(0.66, 0.74, 0.86, 1)
    public var edge = SIMD4<Float>(0.12, 0.12, 0.12, 1)
    public var selectedFace = SIMD4<Float>(0.98, 0.78, 0.45, 1)
    public var selectedEdge = SIMD4<Float>(0.0, 0.45, 1.0, 1)
    public var hoverEdge = SIMD4<Float>(0.0, 0.65, 1.0, 1)
    public var gridMinorColor = SIMD4<Float>(0.80, 0.82, 0.85, 1)
    public var gridMajorColor = SIMD4<Float>(0.62, 0.65, 0.70, 1)
    public var axisX = SIMD4<Float>(0.85, 0.15, 0.15, 1)
    public var axisY = SIMD4<Float>(0.15, 0.65, 0.15, 1)
    public var axisZ = SIMD4<Float>(0.15, 0.30, 0.90, 1)
    /// Grid extent in mm from the origin, and spacing of minor/major lines.
    public var gridExtent: Double = 20_000
    public var gridMinor: Double = 500
    public var gridMajor: Double = 5_000
    /// Draw material textures (else flat material colours).
    public var textures = true
    /// Show glass panes in windows.
    public var showGlass = true
    /// Show door leaves.
    public var showDoors = true

    public init() {}
}
