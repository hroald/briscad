// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "BriscadKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "BriscadCore", targets: ["BriscadCore"]),
        .library(name: "BriscadGeometry", targets: ["BriscadGeometry"]),
        .library(name: "BriscadParametric", targets: ["BriscadParametric"]),
        .library(name: "BriscadModel", targets: ["BriscadModel"]),
        .library(name: "BriscadRules", targets: ["BriscadRules"]),
        .library(name: "BriscadQuantities", targets: ["BriscadQuantities"]),
        .library(name: "BriscadDrawings", targets: ["BriscadDrawings"]),
        .library(name: "BriscadReports", targets: ["BriscadReports"]),
        .library(name: "BriscadIO", targets: ["BriscadIO"]),
        .library(name: "BriscadRender", targets: ["BriscadRender"]),
        .library(name: "BriscadTools", targets: ["BriscadTools"]),
        .executable(name: "briscadctl", targets: ["briscadctl"]),
    ],
    targets: [
        .target(name: "BriscadCore"),
        .target(name: "BriscadGeometry", dependencies: ["BriscadCore"]),
        .target(name: "BriscadParametric", dependencies: ["BriscadCore", "BriscadGeometry"]),
        .target(name: "BriscadModel", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadParametric"]),
        .target(
            name: "BriscadRender",
            dependencies: ["BriscadCore", "BriscadGeometry", "BriscadModel", "BriscadParametric"],
            resources: [.copy("Shaders")],
            linkerSettings: [.linkedFramework("Metal"), .linkedFramework("MetalKit")]
        ),
        .target(name: "BriscadTools", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadModel", "BriscadParametric", "BriscadRender"]),
        .testTarget(name: "BriscadToolsTests", dependencies: ["BriscadTools"]),
        .testTarget(name: "BriscadRenderTests", dependencies: ["BriscadRender"]),
        .executableTarget(name: "briscadctl", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadModel", "BriscadParametric", "BriscadRules", "BriscadDrawings", "BriscadQuantities", "BriscadReports", "BriscadIO"]),
        .testTarget(name: "BriscadCoreTests", dependencies: ["BriscadCore"]),
        .testTarget(name: "BriscadGeometryTests", dependencies: ["BriscadGeometry"]),
        .testTarget(name: "BriscadModelTests", dependencies: ["BriscadModel"]),
        .testTarget(name: "BriscadParametricTests", dependencies: ["BriscadParametric"]),
        .target(name: "BriscadRules", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadParametric", "BriscadModel"], resources: [.copy("Rules")]),
        .testTarget(name: "BriscadRulesTests", dependencies: ["BriscadRules"]),
        .target(name: "BriscadQuantities", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadParametric", "BriscadModel"]),
        .testTarget(name: "BriscadQuantitiesTests", dependencies: ["BriscadQuantities"]),
        .target(name: "BriscadDrawings", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadParametric", "BriscadModel"]),
        .testTarget(name: "BriscadDrawingsTests", dependencies: ["BriscadDrawings"]),
        .target(name: "BriscadIO", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadModel"], resources: [.copy("Render")], linkerSettings: [.linkedFramework("ModelIO")]),
        .testTarget(name: "BriscadIOTests", dependencies: ["BriscadIO", "BriscadDrawings", "BriscadParametric"]),
        .target(name: "BriscadReports", dependencies: ["BriscadCore", "BriscadGeometry", "BriscadModel", "BriscadParametric", "BriscadRules", "BriscadQuantities", "BriscadDrawings", "BriscadIO"]),
        .testTarget(name: "BriscadReportsTests", dependencies: ["BriscadReports"]),
    ],
    swiftLanguageModes: [.v6]
)
