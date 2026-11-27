import Foundation

/// All lengths in Briscad are `Double` millimetres. This is the single place that
/// defines what "equal" means for lengths and angles. Never use ad-hoc epsilons.
public enum Tolerance {
    /// Two lengths closer than this are considered the same point (mm).
    public static let length: Double = 0.01
    /// Two directions closer than this (radians) are considered parallel.
    public static let angle: Double = 1e-6
    /// Squared length tolerance, for comparisons that avoid the square root.
    public static let lengthSquared: Double = length * length

    @inlinable
    public static func equal(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) <= length
    }

    @inlinable
    public static func isZero(_ a: Double) -> Bool {
        abs(a) <= length
    }

    @inlinable
    public static func equalAngle(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) <= angle
    }

    /// Snap a length to the tolerance grid so topology operations see stable values.
    @inlinable
    public static func snap(_ a: Double) -> Double {
        (a / length).rounded() * length
    }
}
