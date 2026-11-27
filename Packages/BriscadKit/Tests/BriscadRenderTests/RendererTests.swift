import BriscadGeometry
import BriscadRender
import Testing

@Suite @MainActor struct RendererTests {
    @Test func pipelinesCompile() throws {
        do {
            _ = try Renderer()
        } catch {
            Issue.record("Renderer failed: \(error)")
        }
    }

    @Test func cameraProjectUnprojectRoundTrip() {
        var cam = Camera()
        cam.target = Vec3(1000, 2000, 0)
        let size = Vec2(800, 600)
        let p = Vec3(1500, 1200, 300)
        let s = cam.project(p, viewportSize: size)!
        let r = cam.ray(at: s, viewportSize: size)
        #expect(r.distance(to: p) < 0.01)
    }
}
