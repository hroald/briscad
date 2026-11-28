import simd

// Layouts must match Shaders.metal exactly.

struct FrameUniforms {
    var viewProjection: simd_float4x4
    var lightDirection: SIMD3<Float>
    var cameraPosition: SIMD3<Float>
    var viewportSize: SIMD2<Float>
    var clipZ: Float
    var useClip: Float
    /// Section plane (nx, ny, nz, d): geometry where dot(n, p) + d > 0 is cut away.
    var sectionPlane: SIMD4<Float> = .zero
    var useSection: Float = 0
    var useShadows: Float = 0
    var pad: SIMD2<Float> = .zero
    var lightViewProjection: simd_float4x4 = matrix_identity_float4x4
}

struct ObjectUniforms {
    var model: simd_float4x4
    var normalMatrix: simd_float4x4
    var color: SIMD4<Float>
    var backColor: SIMD4<Float>
    /// x: mm per texture tile, y: 1 = sample the texture (triplanar), z: 1 = unlit (flat), w: 1 = mirrored tiling.
    var texture: SIMD4<Float> = SIMD4(1000, 0, 0, 0)
}

struct MeshVertex {
    var position: SIMD3<Float>
    var normal: SIMD3<Float>
    /// Texture coordinates (imported models); zero otherwise.
    var uv: SIMD2<Float> = .zero
}

struct LineVertex {
    var position: SIMD3<Float>
    var color: SIMD4<Float>
}

struct ThickVertex {
    var a: SIMD3<Float>
    var b: SIMD3<Float>
    var side: SIMD2<Float>
    var color: SIMD4<Float>
    var width: Float
}

struct TexVertex {
    var position: SIMD3<Float>
    var uv: SIMD2<Float>
}

struct PointVertex {
    var position: SIMD3<Float>
    var color: SIMD4<Float>
    var size: Float
}

extension simd_float4x4 {
    init(converting d: simd_double4x4) {
        self.init(columns: (
            SIMD4<Float>(d.columns.0), SIMD4<Float>(d.columns.1),
            SIMD4<Float>(d.columns.2), SIMD4<Float>(d.columns.3)
        ))
    }
}
