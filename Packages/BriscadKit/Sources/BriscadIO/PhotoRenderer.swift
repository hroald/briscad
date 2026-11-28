import BriscadCore
import BriscadGeometry
import BriscadModel
import Foundation

/// Photorealistic stills on demand: the model is exported to glTF and rendered by Blender's
/// Cycles path tracer in the background (sky and sun, thin window glass, denoised), from a
/// given camera. Needs Blender (/Applications/Blender.app or $BLENDER) and an unsandboxed app.
public final class PhotoRenderer: @unchecked Sendable {
    public struct Request: Sendable {
        /// Camera, millimetres in the model's frame, and its vertical field of view.
        public var eye: Vec3
        public var target: Vec3
        public var fovY: Double
        public var width: Int
        public var height: Int
        public var samples: Int
        /// Sun direction: compass bearing it shines from (degrees, 0 = north, 90 = east) and
        /// height above the horizon.
        public var sunAzimuth: Double
        public var sunElevation: Double
        public init(eye: Vec3, target: Vec3, fovY: Double, width: Int = 1920, height: Int = 1200, samples: Int = 128,
                    sunAzimuth: Double = 255, sunElevation: Double = 18) {
            self.eye = eye; self.target = target; self.fovY = fovY
            self.width = width; self.height = height; self.samples = samples
            self.sunAzimuth = sunAzimuth; self.sunElevation = sunElevation
        }
    }

    public enum RenderError: Error, CustomStringConvertible {
        case noBlender, noScript, failed(String), cancelled
        public var description: String {
            switch self {
            case .noBlender: "Fant ikke Blender. Installer Blender i Programmer (blender.org)."
            case .noScript: "Render-skriptet mangler i programmet."
            case .failed(let s): "Renderingen feilet: \(s)"
            case .cancelled: "Avbrutt"
            }
        }
    }

    private var process: Process?
    private var cancelled = false
    public init() {}

    public static var isAvailable: Bool { FileManager.default.isExecutableFile(atPath: BlenderConverter.blenderPath) }

    /// Stops a running render.
    public func cancel() {
        cancelled = true
        process?.terminate()
    }

    /// Renders `model` to `output` (PNG). `progress` gets a fraction (0…1) and a status line,
    /// on a background queue.
    public func render(_ model: Model, _ r: Request, to output: URL,
                       progress: @escaping @Sendable (Double, String) -> Void) async throws -> URL {
        guard PhotoRenderer.isAvailable else { throw RenderError.noBlender }
        guard let script = Bundle.module.url(forResource: "blender_photo", withExtension: "py", subdirectory: "Render") else { throw RenderError.noScript }
        progress(0, "Eksporterer modellen …")
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("briscad-render-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let glb = work.appendingPathComponent("scene.glb")
        try GLTFExporter.write(model, to: glb)
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        func v(_ p: Vec3) -> String { String(format: "%.4f,%.4f,%.4f", p.x / 1000, p.y / 1000, p.z / 1000) }
        let args = ["--background", "--factory-startup", "--disable-autoexec", "--python", script.path, "--",
                    glb.path, output.path, "\(r.samples)", v(r.eye), v(r.target),
                    String(format: "%.1f,%.1f", r.sunAzimuth, r.sunElevation), "\(r.width)x\(r.height)",
                    String(format: "%.3f", r.fovY * 180 / .pi)]
        progress(0.02, "Starter Blender …")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: BlenderConverter.blenderPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        final class Tail: @unchecked Sendable {
            private let lock = NSLock(); private var text = ""
            func add(_ s: String) { lock.lock(); text = String((text + s).suffix(2000)); lock.unlock() }
            var value: String { lock.lock(); defer { lock.unlock() }; return text }
        }
        let tail = Tail()
        let samples = max(1, r.samples)
        pipe.fileHandleForReading.readabilityHandler = { h in
            guard let s = String(data: h.availableData, encoding: .utf8), !s.isEmpty else { return }
            tail.add(s)
            // Cycles reports "Sample 12/256"; scene loading and denoising have their own lines.
            for line in s.split(whereSeparator: \.isNewline) {
                if let m = line.range(of: #"Sample (\d+)/(\d+)"#, options: .regularExpression) {
                    let parts = line[m].dropFirst(7).split(separator: "/")
                    if let a = Double(parts[0]), let b = Double(parts.count > 1 ? parts[1] : "\(samples)") {
                        progress(0.1 + 0.85 * a / max(b, 1), "Rendrer … \(Int(a))/\(Int(b)) sampler")
                    }
                } else if line.contains("Denoising") {
                    progress(0.96, "Fjerner støy …")
                } else if line.contains("Loading render kernels") || line.contains("Updating") {
                    progress(0.06, "Forbereder scenen …")
                }
            }
        }
        process = p
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.terminationHandler = { _ in c.resume() }    // set before launch: a quick exit still resumes
            do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        process = nil
        if cancelled { throw RenderError.cancelled }
        guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: output.path) else {
            throw RenderError.failed(String(tail.value.suffix(400)))
        }
        progress(1, "Ferdig")
        return output
    }
}
