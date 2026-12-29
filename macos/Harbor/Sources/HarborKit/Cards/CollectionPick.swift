import Foundation

/// The film a collection's card plays (card-preview/collection-pick.ts).
public enum CollectionPick {
    /// The first released film not watched yet, or the first where none or all of them have been.
    public static func film(_ parts: [Meta], today: String, watched: (Meta) -> Bool) -> Meta? {
        let out = parts.filter { m in m.released.map { !$0.isEmpty && !today.isBefore(String($0.prefix(10))) } ?? false }
        return out.first { !watched($0) } ?? out.first
    }

    /// "2001–2011" for a collection's films, or the one year they share.
    public static func years(_ parts: [Meta]) -> String? {
        let years = parts.compactMap { $0.releaseInfo.flatMap { Int($0.prefix(4)) } }.filter { $0 > 0 }
        guard let from = years.min(), let to = years.max() else { return nil }
        return from == to ? String(from) : "\(from)–\(to)"
    }
}
