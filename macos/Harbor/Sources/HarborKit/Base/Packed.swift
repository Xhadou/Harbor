import Foundation

/// An answer kept for later as its compressed text: parsed, a page of a list takes some thirty
/// times the room, and most of what is kept is never asked for again.
struct Packed: Sendable {
    private let data: Data
    private let small: Bool

    init(_ json: JSON) {
        let text = Data(json.serialized.utf8)
        let packed = try? (text as NSData).compressed(using: .lz4) as Data
        data = packed ?? text
        small = packed != nil
    }

    var json: JSON? {
        guard small else { return try? JSON(parsing: data) }
        return (try? (data as NSData).decompressed(using: .lz4) as Data).flatMap { try? JSON(parsing: $0) }
    }
}
