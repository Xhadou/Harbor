import Foundation

/// The address Loaf shares for a title: `harbor://detail/series/tt1190634` (deep-link.ts). `loaf://` is read too, but
/// not yet given out: apps up to Mac 1.4.0 and iPhone 1.3.0 don't know it.
public struct SharedTitle: Hashable, Sendable {
    public var type: String
    public var id: String

    public init(type: String, id: String) { self.type = type; self.id = id }

    public init?(_ text: String) {
        guard let m = text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /(?i:(?:loaf|harbor(?:-mac)?):\/\/detail)\/(movie|series)\/([^\/?#]+).*/),
              let id = String(m.2).removingPercentEncoding, !id.isEmpty else { return nil }
        self.init(type: String(m.1), id: id)
    }

    public var address: String { "harbor://detail/\(type)/\(PlayNext.encode(id))" }
}
