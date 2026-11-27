import Foundation

/// Stable identity for anything stored in a document. Survives save/load.
public struct EntityID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let uuid: UUID

    public init() { uuid = UUID() }
    public init(uuid: UUID) { self.uuid = uuid }

    public init(from decoder: Decoder) throws {
        uuid = try decoder.singleValueContainer().decode(UUID.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(uuid)
    }

    public var description: String { uuid.uuidString.prefix(8).lowercased() }
}
