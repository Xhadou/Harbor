import Foundation

/// The address Harbor shares for a title: `harbor://detail/series/tt1190634` (deep-link.ts).
public struct SharedTitle: Hashable, Sendable {
    public var type: String
    public var id: String

    public init(type: String, id: String) { self.type = type; self.id = id }

    public init?(_ text: String) {
        guard let m = text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /(?i:harbor(?:-mac)?:\/\/detail)\/(movie|series)\/([^\/?#]+).*/),
              let id = String(m.2).removingPercentEncoding, !id.isEmpty else { return nil }
        self.init(type: String(m.1), id: id)
    }

    public var address: String { "harbor://detail/\(type)/\(PlayNext.encode(id))" }
}
