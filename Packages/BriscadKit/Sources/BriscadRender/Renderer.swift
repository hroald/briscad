import BriscadCore
import BriscadGeometry
import BriscadModel
import Metal
import MetalKit
import simd

public enum RendererError: Error {
    case noDevice
    case noLibrary
    case function(String)
}

/// Draws a `Model` into an `MTKView`. Owns GPU buffers per entity and rebuilds
/// them when the document generation changes.
@MainActor
public final class Renderer: NSObject, MTKViewDelegate {
    public let device: MTLDevice
    public var camera = Camera()
    public var style = RenderStyle()
    public var selection: Set<EntityID> = []
    public var hover: EntityID?

    private let queue: MTLCommandQueue
    private let meshPipeline: MTLRenderPipelineState
    private let linePipeline: MTLRenderPipelineState
    private let edgePipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let depthStateLines: MTLDepthStencilState

    private struct GPUMesh {
        var vertices: MTLBuffer
        var indices: MTLBuffer
        var indexCount: Int
        var edges: MTLBuffer
        var edgeCount: Int
        var model: simd_float4x4
        var normalMatrix: simd_float4x4
    }

    private var meshes: [EntityID: GPUMesh] = [:]
    private var meshOrder: [EntityID] = []
    private var builtGeneration = -1
    private var builtModelID: ObjectIdentifier?
    private var gridBuffer: MTLBuffer?
    private var gridVertexCount = 0
    private var gridStyleKey: (Double, Double, Double) = (0, 0, 0)

    public var viewportSize = Vec2(1, 1)
    public var aspect: Double { viewportSize.x / max(1, viewportSize.y) }

    public static let colorPixelFormat = MTLPixelFormat.bgra8Unorm_srgb
    public static let depthPixelFormat = MTLPixelFormat.depth32Float
    public static let sampleCount = 4

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device else { throw RendererError.noDevice }
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw RendererError.noDevice }
        self.queue = queue

        // Compiled from source at startup so the same package works under `swift build`
        // (no Metal toolchain step) and Xcode. The shader is small; this takes milliseconds.
        guard
            let url = Bundle.module.url(forResource: "Shaders", withExtension: "metal", subdirectory: "Shaders"),
            let source = try? String(contentsOf: url, encoding: .utf8),
            let library = try? device.makeLibrary(source: source, options: nil)
        else { throw RendererError.noLibrary }
        func fn(_ name: String) throws -> MTLFunction {
            guard let f = library.makeFunction(name: name) else { throw RendererError.function(name) }
            return f
        }

        let meshDesc = MTLRenderPipelineDescriptor()
        meshDesc.vertexFunction = try fn("mesh_vertex")
        meshDesc.fragmentFunction = try fn("mesh_fragment")
        meshDesc.colorAttachments[0].pixelFormat = Renderer.colorPixelFormat
        meshDesc.depthAttachmentPixelFormat = Renderer.depthPixelFormat
        meshDesc.rasterSampleCount = Renderer.sampleCount
        let meshVD = MTLVertexDescriptor()
        meshVD.attributes[0].format = .float3
        meshVD.attributes[0].offset = 0
        meshVD.attributes[0].bufferIndex = 0
        meshVD.attributes[1].format = .float3
        meshVD.attributes[1].offset = MemoryLayout<MeshVertex>.offset(of: \.normal)!
        meshVD.attributes[1].bufferIndex = 0
        meshVD.layouts[0].stride = MemoryLayout<MeshVertex>.stride
        meshDesc.vertexDescriptor = meshVD
        meshPipeline = try device.makeRenderPipelineState(descriptor: meshDesc)

        let edgeDesc = MTLRenderPipelineDescriptor()
        edgeDesc.vertexFunction = try fn("edge_vertex")
        edgeDesc.fragmentFunction = try fn("line_fragment")
        edgeDesc.colorAttachments[0].pixelFormat = Renderer.colorPixelFormat
        edgeDesc.depthAttachmentPixelFormat = Renderer.depthPixelFormat
        edgeDesc.rasterSampleCount = Renderer.sampleCount
        edgeDesc.vertexDescriptor = meshVD
        edgePipeline = try device.makeRenderPipelineState(descriptor: edgeDesc)

        let lineDesc = MTLRenderPipelineDescriptor()
        lineDesc.vertexFunction = try fn("line_vertex")
        lineDesc.fragmentFunction = try fn("line_fragment")
        lineDesc.colorAttachments[0].pixelFormat = Renderer.colorPixelFormat
        lineDesc.colorAttachments[0].isBlendingEnabled = true
        lineDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        lineDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        lineDesc.depthAttachmentPixelFormat = Renderer.depthPixelFormat
        lineDesc.rasterSampleCount = Renderer.sampleCount
        let lineVD = MTLVertexDescriptor()
        lineVD.attributes[0].format = .float3
        lineVD.attributes[0].offset = 0
        lineVD.attributes[0].bufferIndex = 0
        lineVD.attributes[1].format = .float4
        lineVD.attributes[1].offset = MemoryLayout<LineVertex>.offset(of: \.color)!
        lineVD.attributes[1].bufferIndex = 0
        lineVD.layouts[0].stride = MemoryLayout<LineVertex>.stride
        lineDesc.vertexDescriptor = lineVD
        linePipeline = try device.makeRenderPipelineState(descriptor: lineDesc)

        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .less
        dd.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: dd)!
        let dl = MTLDepthStencilDescriptor()
        dl.depthCompareFunction = .lessEqual
        dl.isDepthWriteEnabled = false
        depthStateLines = device.makeDepthStencilState(descriptor: dl)!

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

    /// Rebuilds GPU buffers if the model changed. Cheap when nothing changed.
    public func update(model: Model, generation: Int) {
        guard generation != builtGeneration else { return }
        builtGeneration = generation
        meshes.removeAll(keepingCapacity: true)
        meshOrder.removeAll(keepingCapacity: true)
        for entity in model.allEntities {
            guard let mesh = entity.content.mesh(), !mesh.isEmpty else { continue }
            guard let gpu = upload(mesh, world: model.worldTransform(of: entity.id)) else { continue }
            meshes[entity.id] = gpu
            meshOrder.append(entity.id)
        }
    }

    private func upload(_ mesh: TriMesh, world: Transform) -> GPUMesh? {
        var verts: [MeshVertex] = []
        verts.reserveCapacity(mesh.positions.count)
        for i in mesh.positions.indices {
            verts.append(MeshVertex(position: mesh.positions[i].float, normal: mesh.normals[i].float))
        }
        let edgePairs = mesh.featureEdges
        var edgeIndices: [UInt32] = []
        edgeIndices.reserveCapacity(edgePairs.count * 2)
        for (a, b) in edgePairs { edgeIndices.append(a); edgeIndices.append(b) }
        guard
            let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<MeshVertex>.stride),
            let ib = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * MemoryLayout<UInt32>.stride),
            let eb = device.makeBuffer(bytes: edgeIndices, length: max(4, edgeIndices.count * MemoryLayout<UInt32>.stride))
        else { return nil }
        let m = world.float
        let n = simd_float4x4(converting: world.matrix.inverse.transpose)
        return GPUMesh(vertices: vb, indices: ib, indexCount: mesh.indices.count,
                       edges: eb, edgeCount: edgeIndices.count, model: m, normalMatrix: n)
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
        // Axes: solid on the positive side, faded on the negative side.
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
    }

    public func draw(in view: MTKView) {
        guard
            let drawable = view.currentDrawable,
            let pass = view.currentRenderPassDescriptor,
            let cmd = queue.makeCommandBuffer(),
            let enc = cmd.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        ensureGrid()

        var frame = FrameUniforms(
            viewProjection: simd_float4x4(converting: camera.viewProjection(aspect: aspect)),
            lightDirection: SIMD3<Float>(0.35, -0.5, 0.8),
            cameraPosition: camera.position.float
        )
        enc.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        enc.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)

        // Faces, pushed back slightly so edges drawn afterwards win the depth test.
        enc.setRenderPipelineState(meshPipeline)
        enc.setDepthStencilState(depthState)
        enc.setFrontFacing(.counterClockwise)
        enc.setCullMode(.none)
        enc.setDepthBias(1, slopeScale: 1, clamp: 0)
        for id in meshOrder {
            guard let m = meshes[id] else { continue }
            let selected = selection.contains(id)
            var obj = ObjectUniforms(
                model: m.model, normalMatrix: m.normalMatrix,
                color: selected ? style.selectedFace : style.faceFront,
                backColor: selected ? style.selectedFace : style.faceBack)
            enc.setVertexBuffer(m.vertices, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.setFragmentBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32,
                                      indexBuffer: m.indices, indexBufferOffset: 0)
        }

        // Edges, on top of the faces.
        enc.setRenderPipelineState(edgePipeline)
        enc.setDepthStencilState(depthStateLines)
        enc.setDepthBias(0, slopeScale: 0, clamp: 0)
        for id in meshOrder {
            guard let m = meshes[id], m.edgeCount > 0 else { continue }
            let edgeColor = selection.contains(id) ? style.selectedEdge : (hover == id ? style.hoverEdge : style.edge)
            var obj = ObjectUniforms(model: m.model, normalMatrix: m.normalMatrix, color: edgeColor, backColor: edgeColor)
            enc.setVertexBuffer(m.vertices, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawIndexedPrimitives(type: .line, indexCount: m.edgeCount, indexType: .uint32,
                                      indexBuffer: m.edges, indexBufferOffset: 0)
        }

        // Grid and axes, drawn last with depth test so geometry occludes them.
        let white = SIMD4<Float>(1, 1, 1, 1)
        enc.setRenderPipelineState(linePipeline)
        if let grid = gridBuffer {
            var obj = ObjectUniforms(model: matrix_identity_float4x4, normalMatrix: matrix_identity_float4x4,
                                     color: white, backColor: white)
            enc.setVertexBuffer(grid, offset: 0, index: 0)
            enc.setVertexBytes(&obj, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            enc.drawPrimitives(type: .line, vertexStart: 0, vertexCount: gridVertexCount)
        }

        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    // MARK: - Picking helpers

    /// Ray through a view point (points, origin bottom-left as AppKit gives it).
    public func ray(at point: Vec2) -> Ray {
        camera.ray(at: point, viewportSize: viewportSize)
    }

    /// Where a ray hits the ground plane, if it does.
    public func groundPoint(_ ray: Ray) -> Vec3? {
        guard let t = Plane.xy.intersect(ray), t > 0 else { return nil }
        return ray.point(at: t)
    }
}
