import BriscadCore
import BriscadGeometry
import BriscadModel
import BriscadParametric
import Foundation
import Metal
import MetalKit
import simd

public enum RendererError: Error, CustomStringConvertible {
    case noDevice
    case noLibrary(String)
    case function(String)

    public var description: String {
        switch self {
        case .noDevice: "No Metal device"
        case .noLibrary(let msg): "Shader compile failed: \(msg)"
        case .function(let name): "Missing shader function \(name)"
        }
    }
}

/// Draws a `Model` plus a `RenderOverlay` into an `MTKView`.
@MainActor
public final class Renderer: NSObject, MTKViewDelegate {
    public let device: MTLDevice
    public var camera = Camera()
    public var style = RenderStyle()
    public var selectedEntities: Set<EntityID> = []
    public var overlay = RenderOverlay()
    /// Interior view: hide everything above this world height.
    public var clipZ: Double?
    /// Section plane: a point on it and the normal of the side that is cut away.
    public var sectionPlane: (point: Vec3, normal: Vec3)?
    /// Model bounds, for fitting the sun's shadow map.
    private var sceneBounds = BBox.empty
    private let shadowPipeline: MTLRenderPipelineState
    private var shadowTexture: MTLTexture?
    private var dummyShadow: MTLTexture?
    /// Bounds to frame on the next draw once the viewport size is known.
    public var pendingFrame: BBox?
    /// Called after the renderer changes the camera on its own (framing).
    public var onCameraChanged: (() -> Void)?

    private let queue: MTLCommandQueue
    private let meshPipeline: MTLRenderPipelineState
    private let flatPipeline: MTLRenderPipelineState
    private let linePipeline: MTLRenderPipelineState
    private let edgePipeline: MTLRenderPipelineState
    private let thickPipeline: MTLRenderPipelineState
    private let pointPipeline: MTLRenderPipelineState
    private let texPipeline: MTLRenderPipelineState
    private let glassPipeline: MTLRenderPipelineState
    private struct Underlay { var texture: MTLTexture; var vertices: MTLBuffer; var model: simd_float4x4; var opacity: Float; var z: Double }
    private var underlays: [Underlay] = []
    private var textureCache: [String: MTLTexture] = [:]
    private let depthWrite: MTLDepthStencilState
    private let depthReadOnly: MTLDepthStencilState
    private let depthOff: MTLDepthStencilState

    private struct GPUMesh {
        var vertices: MTLBuffer?
        var indices: MTLBuffer?
        var indexCount: Int
        var triangleFaces: [SketchMesh.FaceID]
        var edgeVertices: MTLBuffer?
        var edgeVertexCount: Int
        var edgeIDs: [SketchMesh.EdgeID]   // per segment, empty id for primitive edges
        var edgeSegments: [(Vec3, Vec3)]
        var model: simd_float4x4
        var normalMatrix: simd_float4x4
        var world: Transform
        var color: SIMD4<Float>?
        /// Triangles grouped by material slot, each with its resolved material.
        var parts: [GPUPart]
    }

    private struct GPUPart {
        var slot: Int
        var indices: MTLBuffer
        var count: Int
        var material: Material?
        var color: SIMD4<Float>
        var entityKind: Int   // 1 = wall (glass/door toggles apply)
        /// Ventilation parts: the colour of their system, for colour-coded views.
        var systemColor: SIMD4<Float>? = nil
    }

    /// The system colour of a duct, valve or grille (linear RGBA), nil for anything else.
    static func systemColor(of entity: Entity, slot: Int) -> SIMD4<Float>? {
        func lin(_ c: (r: Double, g: Double, b: Double)) -> SIMD4<Float> {
            SIMD4(Float(pow(c.r, 2.2)), Float(pow(c.g, 2.2)), Float(pow(c.b, 2.2)), 1)
        }
        if let d = entity.content.duct { return lin(d.system.colorRGB) }
        if let c = entity.content.cable { return lin(c.role.colorRGB) }
        if entity.content.electricalDevice != nil, slot == 1 { return lin(CableSpec.Role.switchLeg.colorRGB) }
        if let t = entity.content.airTerminal, slot == 0 {
            let system: DuctSpec.System = t.exterior == true ? (t.role == .supply ? .outdoor : .exhaust) : (t.role == .supply ? .supply : .extract)
            return lin(system.colorRGB)
        }
        return nil
    }
    private var materialTextures: [String: MTLTexture] = [:]
    /// The model's asset files (image textures), refreshed with every model upload.
    private var currentAssets: [String: Data] = [:]
    private var whiteTexture: MTLTexture?

    private var meshes: [EntityID: GPUMesh] = [:]
    private var meshOrder: [EntityID] = []
    private var builtGeneration = -1
    private var previewMeshes: [EntityID: GPUMesh] = [:]
    private var builtOverlayVersion = -1
    private var gridBuffer: MTLBuffer?
    private var gridVertexCount = 0
    /// The model has its own ground (a terrain mesh): no grid then.
    private var hasTerrain = false
    private var gridStyleKey: (Double, Double, Double) = (0, 0, 0)

    public var viewportSize = Vec2(1, 1)
    public var drawablePixels = SIMD2<Float>(1, 1)
    public var aspect: Double { viewportSize.x / max(1, viewportSize.y) }

    public static let colorPixelFormat = MTLPixelFormat.bgra8Unorm_srgb
    public static let depthPixelFormat = MTLPixelFormat.depth32Float
    public static let sampleCount = 4

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device else { throw RendererError.noDevice }
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw RendererError.noDevice }
        self.queue = queue

        // Compiled from source at startup so the package works under `swift build` and Xcode.
        guard
            let url = Bundle.module.url(forResource: "Shaders", withExtension: "metal", subdirectory: "Shaders"),
            let source = try? String(contentsOf: url, encoding: .utf8)
        else { throw RendererError.noLibrary("Shaders.metal not found in bundle") }
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: source, options: nil)
        } catch {
            throw RendererError.noLibrary(String(describing: error))
        }
        func fn(_ name: String) throws -> MTLFunction {
            guard let f = library.makeFunction(name: name) else { throw RendererError.function(name) }
            return f
        }
        func pipeline(_ vertex: String, _ fragment: String, _ vd: MTLVertexDescriptor, blend: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = try fn(vertex)
            d.fragmentFunction = try fn(fragment)
            d.colorAttachments[0].pixelFormat = Renderer.colorPixelFormat
            d.depthAttachmentPixelFormat = Renderer.depthPixelFormat
            d.rasterSampleCount = Renderer.sampleCount
            d.vertexDescriptor = vd
            if blend {
                d.colorAttachments[0].isBlendingEnabled = true
                d.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
                d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }

        let meshVD = MTLVertexDescriptor()
        meshVD.attributes[0].format = .float3
        meshVD.attributes[0].offset = 0
        meshVD.attributes[1].format = .float3
        meshVD.attributes[1].offset = MemoryLayout<MeshVertex>.offset(of: \.normal)!
        meshVD.attributes[2].format = .float2
        meshVD.attributes[2].offset = MemoryLayout<MeshVertex>.offset(of: \.uv)!
        meshVD.layouts[0].stride = MemoryLayout<MeshVertex>.stride

        let lineVD = MTLVertexDescriptor()
        lineVD.attributes[0].format = .float3
        lineVD.attributes[0].offset = 0
        lineVD.attributes[1].format = .float4
        lineVD.attributes[1].offset = MemoryLayout<LineVertex>.offset(of: \.color)!
        lineVD.layouts[0].stride = MemoryLayout<LineVertex>.stride

        let thickVD = MTLVertexDescriptor()
        thickVD.attributes[0].format = .float3
        thickVD.attributes[0].offset = 0
        thickVD.attributes[1].format = .float3
        thickVD.attributes[1].offset = MemoryLayout<ThickVertex>.offset(of: \.b)!
        thickVD.attributes[2].format = .float2
        thickVD.attributes[2].offset = MemoryLayout<ThickVertex>.offset(of: \.side)!
        thickVD.attributes[3].format = .float4
        thickVD.attributes[3].offset = MemoryLayout<ThickVertex>.offset(of: \.color)!
        thickVD.attributes[4].format = .float
        thickVD.attributes[4].offset = MemoryLayout<ThickVertex>.offset(of: \.width)!
        thickVD.layouts[0].stride = MemoryLayout<ThickVertex>.stride

        let texVD = MTLVertexDescriptor()
        texVD.attributes[0].format = .float3
        texVD.attributes[0].offset = 0
        texVD.attributes[1].format = .float2
        texVD.attributes[1].offset = MemoryLayout<TexVertex>.offset(of: \.uv)!
        texVD.layouts[0].stride = MemoryLayout<TexVertex>.stride

        let pointVD = MTLVertexDescriptor()
        pointVD.attributes[0].format = .float3
        pointVD.attributes[0].offset = 0
        pointVD.attributes[1].format = .float4
        pointVD.attributes[1].offset = MemoryLayout<PointVertex>.offset(of: \.color)!
        pointVD.attributes[2].format = .float
        pointVD.attributes[2].offset = MemoryLayout<PointVertex>.offset(of: \.size)!
        pointVD.layouts[0].stride = MemoryLayout<PointVertex>.stride

        meshPipeline = try pipeline("mesh_vertex", "mesh_fragment", meshVD, blend: false)
        glassPipeline = try pipeline("mesh_vertex", "mesh_fragment", meshVD, blend: true)
        flatPipeline = try pipeline("mesh_vertex", "flat_fragment", meshVD, blend: true)
        linePipeline = try pipeline("line_vertex", "line_fragment", lineVD, blend: true)
        edgePipeline = try pipeline("edge_vertex", "line_fragment", meshVD, blend: false)
        thickPipeline = try pipeline("thick_vertex", "line_fragment", thickVD, blend: true)
        pointPipeline = try pipeline("point_vertex", "point_fragment", pointVD, blend: true)
        texPipeline = try pipeline("tex_vertex", "tex_fragment", texVD, blend: true)
        let sd = MTLRenderPipelineDescriptor()
        sd.vertexFunction = try fn("shadow_vertex")
        sd.fragmentFunction = try fn("shadow_fragment")
        sd.depthAttachmentPixelFormat = .depth32Float
        sd.vertexDescriptor = meshVD
        shadowPipeline = try device.makeRenderPipelineState(descriptor: sd)

        func depth(_ compare: MTLCompareFunction, write: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)!
        }
        depthWrite = depth(.less, write: true)
        depthReadOnly = depth(.lessEqual, write: false)
        depthOff = depth(.always, write: false)
        super.init()
    }

    public func configure(_ view: MTKView) {
        view.device = device
        view.colorPixelFormat = Renderer.colorPixelFormat
        view.depthStencilPixelFormat = Renderer.depthPixelFormat
        view.sampleCount = Renderer.sampleCount
        view.clearColor = MTLClearColor(
            red: Double(style.background.x), green: Double(style.background.y),
            blue: Double(style.background.z), alpha: 1)
        view.delegate = self
        view.enableSetNeedsDisplay = true
        view.isPaused = true
    }

    // MARK: - Scene upload

    public func update(model: Model, generation: Int) {
        guard generation != builtGeneration else { return }
        builtGeneration = generation
        meshes.removeAll(keepingCapacity: true)
        meshOrder.removeAll(keepingCapacity: true)
        underlays.removeAll()
        currentAssets = model.assets
        sceneBounds = model.bounds
        // A modelled terrain (a visible mesh over 10 × 10 m) replaces the ground grid, which
        // would otherwise show through it wherever the ground lies below the zero level.
        hasTerrain = model.allEntities.contains { e in
            guard model.isVisible(e.id), case .mesh(let m) = e.content else { return false }
            let b = m.bounds
            return b.max.x - b.min.x > 10_000 && b.max.y - b.min.y > 10_000
        }
        for entity in model.allEntities where model.isVisible(entity.id) {
            guard let img = entity.content.image, let data = model.assets[img.asset] else { continue }
            let world = model.worldTransform(of: entity.id)
            if textureCache[img.asset] == nil {
                let loader = MTKTextureLoader(device: device)
                textureCache[img.asset] = try? loader.newTexture(data: data, options: [.SRGB: false, .generateMipmaps: true, .origin: MTKTextureLoader.Origin.bottomLeft])
            }
            guard let tex = textureCache[img.asset] else { continue }
            let w = Float(img.width), h = Float(img.height)
            let verts: [TexVertex] = [
                TexVertex(position: SIMD3(0, 0, 0), uv: SIMD2(0, 0)), TexVertex(position: SIMD3(w, 0, 0), uv: SIMD2(1, 0)), TexVertex(position: SIMD3(w, h, 0), uv: SIMD2(1, 1)),
                TexVertex(position: SIMD3(0, 0, 0), uv: SIMD2(0, 0)), TexVertex(position: SIMD3(w, h, 0), uv: SIMD2(1, 1)), TexVertex(position: SIMD3(0, h, 0), uv: SIMD2(0, 1)),
            ]
            guard let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<TexVertex>.stride) else { continue }
            underlays.append(Underlay(texture: tex, vertices: vb, model: world.float, opacity: Float(img.opacity), z: world.apply(toPoint: .zero).z))
        }
        // Entities on hidden tags (layers) are not drawn.
        for entity in model.drawableEntities where model.isVisible(entity.id) {
            let world = model.worldTransform(of: entity.id)
            var mesh = entity.content.mesh() ?? TriMesh()
            var faces: [SketchMesh.FaceID] = []
            // Cables are thin tubes: no edge lines, so their colour reads at any distance.
            // Imported models (furniture with photographed materials) are drawn without CAD
            // edge lines too; their dense meshes would make edges costly and noisy.
            let noEdges = entity.content.cable != nil || entity.content.isMesh && mesh.triangleCount > 2000
            var segments: [(Vec3, Vec3)] = noEdges ? [] : mesh.featureEdges.map { (mesh.positions[Int($0.0)], mesh.positions[Int($0.1)]) }
            var edgeIDs: [SketchMesh.EdgeID] = Array(repeating: SketchMesh.EdgeID(0), count: segments.count)
            faces = Array(repeating: SketchMesh.FaceID(0), count: mesh.triangleCount)
            if !entity.geometry.isEmpty {
                let r = entity.geometry.renderable()
                mesh.append(r.mesh)
                faces += r.triangleFaces
                segments += r.edgeSegments.map { ($0.1, $0.2) }
                edgeIDs += r.edgeSegments.map { $0.0 }
            }
            guard var gpu = upload(mesh: mesh, faces: faces, segments: segments, edgeIDs: edgeIDs, world: world) else { continue }
            gpu.color = entity.displayColor
            // Split the triangles by material slot; sketch geometry (appended last) has no slots.
            var bySlot: [Int: [UInt32]] = [:]
            for t in 0..<mesh.triangleCount {
                let slot = Int(mesh.slot(ofTriangle: t))
                bySlot[slot, default: []] += [mesh.indices[t * 3], mesh.indices[t * 3 + 1], mesh.indices[t * 3 + 2]]
            }
            var parts: [GPUPart] = []
            let isWall = entity.content.wall != nil
            for (slot, idx) in bySlot.sorted(by: { $0.key < $1.key }) {
                guard let ib = device.makeBuffer(bytes: idx, length: idx.count * 4) else { continue }
                let material = model.settings.material(entity.materialID(slot: slot))
                // Painted colour wins for the main surface; parts take their material's colour.
                let color: SIMD4<Float> = (slot == 0 ? entity.color : nil) ?? material?.color ?? entity.displayColor ?? style.faceFront
                parts.append(GPUPart(slot: slot, indices: ib, count: idx.count, material: material, color: color, entityKind: isWall ? 1 : 0,
                                     systemColor: Self.systemColor(of: entity, slot: slot)))
            }
            gpu.parts = parts
            meshes[entity.id] = gpu
            meshOrder.append(entity.id)
        }
    }

    /// Orthographic view-projection from the sun over the model's bounds (Metal depth 0…1).
    private func lightViewProjection(direction: SIMD3<Float>) -> simd_float4x4 {
        let box = sceneBounds.isEmpty ? BBox(min: Vec3(-5000, -5000, 0), max: Vec3(5000, 5000, 5000)) : sceneBounds
        let c = box.center.float
        let r = Float(max(box.diagonal / 2, 1000)) + 500
        let l = simd_normalize(direction)
        let eye = c + l * (2 * r)
        let f = simd_normalize(c - eye)
        let up: SIMD3<Float> = abs(f.z) > 0.99 ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
        let s = simd_normalize(simd_cross(f, up)), u = simd_cross(s, f)
        let view = simd_float4x4(rows: [
            SIMD4(s.x, s.y, s.z, -simd_dot(s, eye)),
            SIMD4(u.x, u.y, u.z, -simd_dot(u, eye)),
            SIMD4(-f.x, -f.y, -f.z, simd_dot(f, eye)),
            SIMD4(0, 0, 0, 1),
        ])
        let near: Float = 1, far = 4 * r
        let proj = simd_float4x4(rows: [
            SIMD4(1 / r, 0, 0, 0),
            SIMD4(0, 1 / r, 0, 0),
            SIMD4(0, 0, -1 / (far - near), -near / (far - near)),
            SIMD4(0, 0, 0, 1),
        ])
        return proj * view
    }

    /// Depth from the sun into the shadow map: every opaque part, glass and hidden parts skipped.
    private func encodeShadowPass(_ cmd: MTLCommandBuffer, frame: inout FrameUniforms) {
        let size = 4096
        if shadowTexture == nil {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            shadowTexture = device.makeTexture(descriptor: d)
        }
        guard let tex = shadowTexture else { return }
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = tex
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(shadowPipeline)
        enc.setDepthStencilState(depthWrite)
        enc.setCullMode(.none)
        enc.setDepthBias(2, slopeScale: 2, clamp: 0)
        enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        for id in meshOrder {
            guard let m = meshes[id], let vb = m.vertices else { continue }
            var obj = ObjectUniforms(model: m.model, normalMatrix: m.normalMatrix, color: .one, backColor: .one)
            enc.setVertexBuffer(vb, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            for part in m.parts where part.color.w >= 0.999 && !(part.entityKind == 1 && ((part.slot == 3 && !style.showGlass) || ((part.slot == 4 || part.slot == 6) && !style.showDoors))) {
                enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32, indexBuffer: part.indices, indexBufferOffset: 0)
            }
        }
        enc.endEncoding()
    }

    private func dummyShadowTexture() -> MTLTexture? {
        if let d = dummyShadow { return d }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 1, height: 1, mipmapped: false)
        desc.usage = [.shaderRead, .renderTarget]
        desc.storageMode = .private
        dummyShadow = device.makeTexture(descriptor: desc)
        return dummyShadow
    }

    private func texture(for material: Material) -> MTLTexture? {
        let key = material.imageAsset.map { "img:" + $0 } ?? material.id
        if let t = materialTextures[key] { return t }
        if let asset = material.imageAsset {
            guard let data = currentAssets[asset] else { return nil }
            let loader = MTKTextureLoader(device: device)
            let t = try? loader.newTexture(data: data, options: [.SRGB: false, .generateMipmaps: true, .origin: MTKTextureLoader.Origin.bottomLeft])
            materialTextures[key] = t
            return t
        }
        guard let t = TextureSynth.makeTexture(material, device: device) else { return nil }
        if let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: t)
            blit.endEncoding()
            cmd.commit()
        }
        materialTextures[material.id] = t
        return t
    }

    private func fallbackTexture() -> MTLTexture? {
        if let w = whiteTexture { return w }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let t = device.makeTexture(descriptor: desc) else { return nil }
        var px: [UInt8] = [255, 255, 255, 255]
        px.withUnsafeMutableBytes { t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 4) }
        whiteTexture = t
        return t
    }

    private func upload(mesh: TriMesh, faces: [SketchMesh.FaceID], segments: [(Vec3, Vec3)],
                        edgeIDs: [SketchMesh.EdgeID], world: Transform) -> GPUMesh? {
        var verts: [MeshVertex] = []
        verts.reserveCapacity(mesh.positions.count)
        let hasUV = mesh.uvs.count == mesh.positions.count
        for i in mesh.positions.indices {
            let uv: SIMD2<Float> = hasUV ? SIMD2(Float(mesh.uvs[i].x), Float(mesh.uvs[i].y)) : .zero
            verts.append(MeshVertex(position: mesh.positions[i].float, normal: mesh.normals[i].float, uv: uv))
        }
        var edgeVerts: [MeshVertex] = []
        edgeVerts.reserveCapacity(segments.count * 2)
        for (a, b) in segments {
            edgeVerts.append(MeshVertex(position: a.float, normal: .zero))
            edgeVerts.append(MeshVertex(position: b.float, normal: .zero))
        }
        let vb = verts.isEmpty ? nil : device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<MeshVertex>.stride)
        let ib = mesh.indices.isEmpty ? nil : device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * MemoryLayout<UInt32>.stride)
        let eb = edgeVerts.isEmpty ? nil : device.makeBuffer(bytes: edgeVerts, length: edgeVerts.count * MemoryLayout<MeshVertex>.stride)
        return GPUMesh(vertices: vb, indices: ib, indexCount: mesh.indices.count, triangleFaces: faces,
                       edgeVertices: eb, edgeVertexCount: edgeVerts.count, edgeIDs: edgeIDs, edgeSegments: segments,
                       model: world.float, normalMatrix: simd_float4x4(converting: world.matrix.inverse.transpose), world: world, parts: [])
    }

    private func updatePreviews(model: Model) {
        guard overlay.version != builtOverlayVersion else { return }
        builtOverlayVersion = overlay.version
        previewMeshes.removeAll()
        for (id, preview) in overlay.previews {
            let world = model.worldTransform(of: id)
            let faces = Array(repeating: SketchMesh.FaceID(0), count: preview.mesh.triangleCount)
            let ids = Array(repeating: SketchMesh.EdgeID(0), count: preview.edges.count)
            if let gpu = upload(mesh: preview.mesh, faces: faces, segments: preview.edges, edgeIDs: ids, world: world) {
                previewMeshes[id] = gpu
            }
        }
    }

    private func ensureGrid() {
        let key = (style.gridExtent, style.gridMinor, style.gridMajor)
        if gridBuffer != nil, key == gridStyleKey { return }
        gridStyleKey = key
        var lines: [LineVertex] = []
        let e = Float(style.gridExtent)
        var x = -style.gridExtent
        while x <= style.gridExtent + 0.5 {
            let isMajor = abs(x.remainder(dividingBy: style.gridMajor)) < 0.5
            let isAxis = abs(x) < 0.5
            let c = isMajor ? style.gridMajorColor : style.gridMinorColor
            if !isAxis {
                let xf = Float(x)
                lines.append(LineVertex(position: SIMD3(xf, -e, 0), color: c))
                lines.append(LineVertex(position: SIMD3(xf, e, 0), color: c))
                lines.append(LineVertex(position: SIMD3(-e, xf, 0), color: c))
                lines.append(LineVertex(position: SIMD3(e, xf, 0), color: c))
            }
            x += style.gridMinor
        }
        let axes: [(SIMD3<Float>, SIMD4<Float>)] = [
            (SIMD3(1, 0, 0), style.axisX), (SIMD3(0, 1, 0), style.axisY), (SIMD3(0, 0, 1), style.axisZ),
        ]
        for (d, c) in axes {
            lines.append(LineVertex(position: .zero, color: c))
            lines.append(LineVertex(position: d * e, color: c))
            var faded = c
            faded.w = 0.35
            lines.append(LineVertex(position: .zero, color: faded))
            lines.append(LineVertex(position: -d * e, color: faded))
        }
        gridVertexCount = lines.count
        gridBuffer = device.makeBuffer(bytes: lines, length: lines.count * MemoryLayout<LineVertex>.stride)
    }

    // MARK: - MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let scale = view.window?.backingScaleFactor ?? 2
        viewportSize = Vec2(Double(size.width) / scale, Double(size.height) / scale)
        drawablePixels = SIMD2<Float>(Float(size.width), Float(size.height))
    }

    private var lastModel: Model?

    /// Call before drawing so previews can be positioned.
    public func prepare(model: Model, generation: Int) {
        update(model: model, generation: generation)
        lastModel = model
        updatePreviews(model: model)
    }

    public func draw(in view: MTKView) {
        if let box = pendingFrame, view.drawableSize.width > 1 {
            let scale = view.window?.backingScaleFactor ?? 2
            viewportSize = Vec2(Double(view.drawableSize.width) / scale, Double(view.drawableSize.height) / scale)
            drawablePixels = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
            camera.frame(box, aspect: aspect)
            pendingFrame = nil
            onCameraChanged?()
        }
        guard
            let drawable = view.currentDrawable,
            let pass = view.currentRenderPassDescriptor,
            let cmd = queue.makeCommandBuffer()
        else { return }
        ensureGrid()
        let lightDir = SIMD3<Float>(0.35, -0.5, 0.8)
        let lightVP = lightViewProjection(direction: lightDir)
        var section = SIMD4<Float>.zero
        if let sp = sectionPlane {
            let n = sp.normal.normalized
            section = SIMD4(Float(n.x), Float(n.y), Float(n.z), Float(-n.dot(sp.point)))
        }
        var shadowFrame = FrameUniforms(viewProjection: simd_float4x4(converting: camera.viewProjection(aspect: aspect)), lightDirection: lightDir,
                                        cameraPosition: camera.position.float, viewportSize: drawablePixels, clipZ: Float(clipZ ?? 0), useClip: clipZ == nil ? 0 : 1,
                                        sectionPlane: section, useSection: sectionPlane == nil ? 0 : 1, useShadows: style.shadows ? 1 : 0,
                                        lightViewProjection: lightVP)
        if style.shadows && style.mode.drawsFaces && style.mode != .hiddenLine && style.mode != .xray {
            encodeShadowPass(cmd, frame: &shadowFrame)
        }
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        var frame = shadowFrame
        if shadowTexture == nil || !style.shadows { frame.useShadows = 0 }
        enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFrontFacing(.counterClockwise)
        enc.setCullMode(.none)
        enc.setFragmentTexture(frame.useShadows > 0.5 ? shadowTexture : dummyShadowTexture(), index: 1)

        func meshFor(_ id: EntityID) -> GPUMesh? { previewMeshes[id] ?? meshes[id] }
        let drawIDs = meshOrder + previewMeshes.keys.filter { meshes[$0] == nil }

        // Faces, pushed back so edges win the depth test. Each material part is drawn with
        // its own colour/texture; translucent parts (glass) come after everything opaque.
        enc.setRenderPipelineState(meshPipeline)
        enc.setDepthStencilState(depthWrite)
        enc.setDepthBias(1, slopeScale: 1, clamp: 0)
        var translucent: [(GPUMesh, GPUPart, Bool)] = []
        var coded: [(GPUMesh, GPUPart, Bool)] = []
        func hidden(_ part: GPUPart) -> Bool {
            part.entityKind == 1 && ((part.slot == 3 && !style.showGlass) || ((part.slot == 4 || part.slot == 6) && !style.showDoors))
        }
        let mode = style.mode
        func drawPart(_ m: GPUMesh, _ part: GPUPart, selected: Bool) {
            guard let vb = m.vertices else { return }
            let textured = style.textures && (part.material?.hasTexture ?? false) && mode != .monochrome && mode != .hiddenLine && mode != .xray
                && !(style.systemColors && part.systemColor != nil)
            var base = part.color
            let coded = style.systemColors ? part.systemColor : nil
            if let c = coded, mode != .hiddenLine && mode != .wireframe {
                // Colour-coded ventilation: flat system colour, solid even in X-ray.
                base = c
            } else {
            switch mode {
            case .monochrome: base = SIMD4(style.faceFront.x, style.faceFront.y, style.faceFront.z, part.color.w)
            case .hiddenLine: base = SIMD4(1, 1, 1, 1)
            case .xray: base = SIMD4(part.color.x, part.color.y, part.color.z, min(part.color.w, 0.28))
            default: break
            }
            }
            // Lamp diffusers glow: drawn at their own colour, unshaded (not in X-ray or mono).
            let glowing = (part.material?.isEmissive ?? false) && !selected && (mode == .shaded || mode == .shadedWithEdges)
            let unlit = mode == .hiddenLine || glowing
            let front = selected ? style.selectedFace : base
            let back = selected ? style.selectedFace : (mode == .hiddenLine ? base : SIMD4(base.x * 0.8, base.y * 0.82, base.z * 0.88, base.w))
            var obj = ObjectUniforms(model: m.model, normalMatrix: m.normalMatrix, color: front, backColor: back,
                                     texture: SIMD4(Float(part.material?.scale ?? 1000), textured ? 1 : 0, unlit ? 1 : 0,
                                                     (part.material?.uvMapped ?? false) ? 2 : ((part.material?.mirrorTiling ?? false) ? 1 : 0)))
            enc.setVertexBuffer(vb, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.setFragmentBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.setFragmentTexture(textured ? (part.material.flatMap { texture(for: $0) } ?? fallbackTexture()) : fallbackTexture(), index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32, indexBuffer: part.indices, indexBufferOffset: 0)
        }
        for id in drawIDs where mode.drawsFaces {
            guard let m = meshFor(id), let vb = m.vertices, let ib = m.indices, m.indexCount > 0 else { continue }
            let selected = selectedEntities.contains(id)
            if m.parts.isEmpty {
                // Previews and sketch-only meshes: one colour.
                let front = m.color ?? style.faceFront
                let back = m.color.map { SIMD4($0.x * 0.75, $0.y * 0.78, $0.z * 0.85, $0.w) } ?? style.faceBack
                var obj = ObjectUniforms(model: m.model, normalMatrix: m.normalMatrix,
                                         color: selected ? style.selectedFace : front, backColor: selected ? style.selectedFace : back)
                enc.setVertexBuffer(vb, offset: 0, index: 0)
                enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentTexture(fallbackTexture(), index: 0)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
                continue
            }
            for part in m.parts where !hidden(part) {
                let solidCoded = style.systemColors && part.systemColor != nil
                // X-ray: colour-coded ventilation goes on top of the see-through building.
                if mode == .xray && solidCoded && !selected { coded.append((m, part, selected)); continue }
                if (part.color.w < 0.999 || mode == .xray) && !selected { translucent.append((m, part, selected)); continue }
                drawPart(m, part, selected: selected)
            }
        }
        if !translucent.isEmpty {
            enc.setRenderPipelineState(glassPipeline)
            enc.setDepthStencilState(depthReadOnly)
            for (m, part, selected) in translucent { drawPart(m, part, selected: selected) }
            enc.setRenderPipelineState(meshPipeline)
            enc.setDepthStencilState(depthWrite)
        }
        // The translucent pass wrote no depth, so these land over it and still hide each other.
        for (m, part, selected) in coded { drawPart(m, part, selected: selected) }

        // Underlay images: on top of floors (depth read-only, slight bias towards the eye).
        if !underlays.isEmpty {
            enc.setRenderPipelineState(texPipeline)
            enc.setDepthStencilState(depthReadOnly)
            enc.setDepthBias(-2, slopeScale: -1, clamp: 0)
            for u in underlays {
                var obj = ObjectUniforms(model: u.model, normalMatrix: matrix_identity_float4x4, color: SIMD4(1, 1, 1, u.opacity), backColor: SIMD4(1, 1, 1, u.opacity))
                enc.setVertexBuffer(u.vertices, offset: 0, index: 0)
                enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentTexture(u.texture, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }
            enc.setDepthBias(0, slopeScale: 0, clamp: 0)
        }

        // Face highlights: translucent overlay on the chosen triangles.
        if !overlay.faceHighlights.isEmpty {
            enc.setRenderPipelineState(flatPipeline)
            enc.setDepthStencilState(depthReadOnly)
            enc.setDepthBias(0, slopeScale: 0, clamp: 0)
            for h in overlay.faceHighlights {
                guard let m = meshes[h.entity], let vb = m.vertices, let ib = m.indices else { continue }
                var idx: [UInt32] = []
                let src = ib.contents().bindMemory(to: UInt32.self, capacity: m.indexCount)
                for (t, f) in m.triangleFaces.enumerated() where f == h.face {
                    idx += [src[t * 3], src[t * 3 + 1], src[t * 3 + 2]]
                }
                guard !idx.isEmpty, let hb = device.makeBuffer(bytes: idx, length: idx.count * 4) else { continue }
                var obj = ObjectUniforms(model: m.model, normalMatrix: m.normalMatrix, color: h.color, backColor: h.color)
                enc.setVertexBuffer(vb, offset: 0, index: 0)
                enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.setFragmentBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: idx.count, indexType: .uint32, indexBuffer: hb, indexBufferOffset: 0)
            }
        }

        // Entity edges.
        enc.setRenderPipelineState(edgePipeline)
        enc.setDepthStencilState(depthReadOnly)
        enc.setDepthBias(0, slopeScale: 0, clamp: 0)
        for id in drawIDs where mode.drawsEdges {
            guard let m = meshFor(id), let eb = m.edgeVertices, m.edgeVertexCount > 0 else { continue }
            let color = selectedEntities.contains(id) ? style.selectedEdge : style.edge
            var obj = ObjectUniforms(model: m.model, normalMatrix: m.normalMatrix, color: color, backColor: color)
            enc.setVertexBuffer(eb, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawPrimitives(type: .line, vertexStart: 0, vertexCount: m.edgeVertexCount)
        }

        // Thick lines: highlighted edges (depth tested) and overlay lines.
        var thickDepth: [ThickVertex] = []
        var thickTop: [ThickVertex] = []
        for h in overlay.edgeHighlights {
            guard let m = meshes[h.entity] else { continue }
            for (i, eid) in m.edgeIDs.enumerated() where eid == h.edge {
                let (a, b) = m.edgeSegments[i]
                appendThick(&thickDepth, m.world.apply(toPoint: a), m.world.apply(toPoint: b), h.color, h.width)
            }
        }
        for l in overlay.lines {
            if l.depthTested { appendThick(&thickDepth, l.a, l.b, l.color, l.width) } else { appendThick(&thickTop, l.a, l.b, l.color, l.width) }
        }
        if let (a, b) = overlay.screenRect {
            // Rubber band: four screen-space lines placed just in front of the camera.
            func world(_ s: Vec2) -> Vec3 { let r = ray(at: s); return r.point(at: camera.nearPlane * 4) }
            let corners = [Vec2(a.x, a.y), Vec2(b.x, a.y), Vec2(b.x, b.y), Vec2(a.x, b.y)].map(world)
            let col = SIMD4<Float>(0.0, 0.45, 1.0, 0.9)
            for i in 0..<4 { appendThick(&thickTop, corners[i], corners[(i + 1) % 4], col, 1.5) }
        }
        enc.setRenderPipelineState(thickPipeline)
        drawThick(enc, thickDepth, depthReadOnly)
        drawThick(enc, thickTop, depthOff)

        // Grid and axes.
        let white = SIMD4<Float>(1, 1, 1, 1)
        enc.setRenderPipelineState(linePipeline)
        enc.setDepthStencilState(depthReadOnly)
        if let grid = gridBuffer, !hasTerrain {
            var obj = ObjectUniforms(model: matrix_identity_float4x4, normalMatrix: matrix_identity_float4x4, color: white, backColor: white)
            enc.setVertexBuffer(grid, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawPrimitives(type: .line, vertexStart: 0, vertexCount: gridVertexCount)
        }

        // Overlay points, always on top.
        if !overlay.points.isEmpty {
            let scale = drawablePixels.x / Float(max(1, viewportSize.x))
            let pts = overlay.points.map { PointVertex(position: $0.position.float, color: $0.color, size: $0.size * scale) }
            if let pb = device.makeBuffer(bytes: pts, length: pts.count * MemoryLayout<PointVertex>.stride) {
                enc.setRenderPipelineState(pointPipeline)
                enc.setDepthStencilState(depthOff)
                enc.setVertexBuffer(pb, offset: 0, index: 0)
                enc.drawPrimitives(type: .point, vertexStart: 0, vertexCount: pts.count)
            }
        }

        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    private func appendThick(_ out: inout [ThickVertex], _ a: Vec3, _ b: Vec3, _ color: SIMD4<Float>, _ width: Float) {
        let scale = drawablePixels.x / Float(max(1, viewportSize.x))
        let w = width * scale
        let af = a.float, bf = b.float
        let corners: [SIMD2<Float>] = [[0, -1], [1, -1], [1, 1], [0, -1], [1, 1], [0, 1]]
        for c in corners { out.append(ThickVertex(a: af, b: bf, side: c, color: color, width: w)) }
    }

    private func drawThick(_ enc: MTLRenderCommandEncoder, _ verts: [ThickVertex], _ depth: MTLDepthStencilState) {
        guard !verts.isEmpty, let b = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<ThickVertex>.stride) else { return }
        enc.setDepthStencilState(depth)
        enc.setVertexBuffer(b, offset: 0, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: verts.count)
    }

    // MARK: - Picking helpers

    public func ray(at point: Vec2) -> Ray {
        camera.ray(at: point, viewportSize: viewportSize)
    }

    public func groundPoint(_ ray: Ray) -> Vec3? {
        guard let t = Plane.xy.intersect(ray), t > 0 else { return nil }
        return ray.point(at: t)
    }
}
