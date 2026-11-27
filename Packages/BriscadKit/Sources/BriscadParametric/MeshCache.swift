import BriscadCore
import BriscadGeometry
import Foundation

/// Caches generated meshes and snap points per parametric object so picking, bounds and
/// rendering do not regenerate geometry on every access. Keyed by the object's value.
public final class MeshCache: @unchecked Sendable {
    public static let shared = MeshCache()

    private struct Entry { var mesh: TriMesh; var snaps: [Vec3]; var tick: UInt64 }
    private var entries: [ParametricObject: Entry] = [:]
    private var tick: UInt64 = 0
    private let lock = NSLock()
    private let limit = 512

    public func mesh(for object: ParametricObject) -> TriMesh { entry(for: object).mesh }
    public func snapPoints(for object: ParametricObject) -> [Vec3] { entry(for: object).snaps }

    private func entry(for object: ParametricObject) -> Entry {
        lock.lock()
        if var e = entries[object] {
            tick += 1
            e.tick = tick
            entries[object] = e
            lock.unlock()
            return e
        }
        lock.unlock()
        let generated = Entry(mesh: object.generateMesh(), snaps: object.generateSnapPoints(), tick: 0)
        lock.lock()
        tick += 1
        var e = generated
        e.tick = tick
        entries[object] = e
        if entries.count > limit, let oldest = entries.min(by: { $0.value.tick < $1.value.tick }) {
            entries[oldest.key] = nil
        }
        lock.unlock()
        return e
    }
}
