import BriscadCore

/// Navigation-only tool: the viewport orbits on drag, pans with option, zooms with scroll.
@MainActor
public final class OrbitTool: Tool {
    public let id = ToolID.orbit
    public init() {}
    public func activate(_ env: ToolEnvironment) { env.status = "Dra for å rotere, alt-dra for å panorere, rull for å zoome. Mellomrom går tilbake til Velg." }
    public func deactivate(_ env: ToolEnvironment) {}
    public func handle(_ event: ToolEvent, _ env: ToolEnvironment) {
        if case .key(.escape, _) = event { env.setTool(.select) }
    }
}
