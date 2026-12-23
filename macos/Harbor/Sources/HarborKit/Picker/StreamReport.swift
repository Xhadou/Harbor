import Foundation

/// The issue a viewer can open when nothing played (auto-exhausted-modal.tsx): the words are for whoever reads it.
public struct StreamReport: Sendable {
    public var title: String, id: String, tried: Int
    static let issues = "https://github.com/Xhadou/Harbor/issues/new"
    public init(title: String, id: String, tried: Int) { self.title = title; self.id = id; self.tried = tried }

    public var url: URL? {
        let body = "Title: \(title)\nIMDb: \(id)\nStreams tried: \(tried)\n\nWhat happened: Harbor could not find a working stream automatically.\n\n(Add any extra detail here)"
        func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.!~*'()")).intersection(.init(charactersIn: "\u{0}"..."\u{7f}"))) ?? "" }
        return URL(string: "\(Self.issues)?title=\(encoded("Harbor: no working stream for \(title)"))&body=\(encoded(body))")
    }
}
