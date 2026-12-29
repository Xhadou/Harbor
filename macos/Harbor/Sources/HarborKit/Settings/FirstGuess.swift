import Foundation

/// What a first run takes from the Mac itself, so the first page is already in its language
/// (region-cascade.tsx `useFirstRunLocaleDetect`).
public struct FirstGuess: Hashable, Sendable {
    /// Nil where English is right already.
    public var language: String?
    /// Nil where it is the one Harbor starts with, or none it knows.
    public var region: String?

    /// `preferred` and `region` as the system has them. Only its first language counts: a second one
    /// is what somebody can read too, not what they want menus in.
    public init(preferred: [String], region: String?, regions: [String]) {
        let first = preferred.first?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased()
        language = first.flatMap { l in l != "en" && Words.languages.contains { $0.code == l } ? l : nil }
        let r = region?.uppercased()
        self.region = r.flatMap { $0 != "US" && regions.contains($0) ? $0 : nil }
    }

    public var isEmpty: Bool { language == nil && region == nil }
}
