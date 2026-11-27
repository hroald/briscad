import BriscadCore
import BriscadGeometry

public struct Modifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let shift = Modifiers(rawValue: 1)
    public static let option = Modifiers(rawValue: 2)
    public static let command = Modifiers(rawValue: 4)
    public static let control = Modifiers(rawValue: 8)
}

/// A pointer position in the viewport: screen point (points, origin bottom-left) and the
/// world ray through it.
public struct ToolInput: Sendable {
    public var screen: Vec2
    public var ray: Ray
    public var modifiers: Modifiers

    public init(screen: Vec2, ray: Ray, modifiers: Modifiers = []) {
        self.screen = screen
        self.ray = ray
        self.modifiers = modifiers
    }
}

public enum ToolKey: Sendable, Equatable {
    case escape, delete, enter, arrowUp, arrowDown, arrowLeft, arrowRight
}

public enum ToolEvent: Sendable {
    case move(ToolInput)
    case down(ToolInput)
    case drag(ToolInput)
    case up(ToolInput)
    case doubleClick(ToolInput)
    /// Text committed from the value control box, e.g. `2400`, `600;400`, `2.4m`.
    case typed(String)
    case key(ToolKey, Modifiers)
}
