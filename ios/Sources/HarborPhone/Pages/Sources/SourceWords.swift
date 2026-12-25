import HarborKit
import SwiftUI

/// A source in the three things that tell one from another: its quality, its picture and sound, its size and where it is from.
struct SourceWords: Equatable {
    var quality: String
    var picture: String
    var origin: String

    /// `services`: those the profile has a key for.
    @MainActor init(_ s: TableSource, services: [PickDebrid]) {
        let p = s.source.parsed, facts = SourceDescription.facts(p), size = SourceDescription.formatSize(s.size)
        let known = p.resolution != .sd || facts.quality != "Unknown quality"
        quality = known ? p.resolution.rawValue : tr("Unknown quality")
        // "4K Remux" is a 4K, and a remux.
        let release = known ? facts.quality.dropFirst(p.resolution.rawValue.count).trimmingCharacters(in: .whitespaces) : ""
        picture = TitleLine.joined(facts.facts.filter { $0 != size })
        let holds = services.filter { p.inLibrary[$0.slug] == true || p.cached[$0.slug] == true }.map(\.name)
        let place = s.opensPage ? tr("External") : holds.isEmpty ? s.addonName : holds.joined(separator: " + ")
        origin = TitleLine.joined([size, release, place, p.playsFromPeers && !s.opensPage ? tr("Not cached yet") : nil])
    }
}

enum SourceOrder {
    /// The best match on top, the rest as it was; only where nobody asked for another order.
    static func bestFirst(_ rows: [TableSource], best: ScoredStream?, sort: SourceSort) -> (rows: [TableSource], best: String?) {
        guard sort == .default, let best, let i = rows.firstIndex(where: { $0.source == best }) else { return (rows, nil) }
        var out = rows
        out.insert(out.remove(at: i), at: 0)
        return (out, out[0].id)
    }
}
