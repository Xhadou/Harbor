import HarborKit

/// Where a source would come from, in words (modern-row.tsx `Availability`), and how many share it.
@MainActor
func sourceNotes(_ s: ParsedStream, _ center: DebridCenter) -> [String] {
    let services = center.desk.services, torrent = TorrentSource(s.stream) != nil
    let names = { (has: [DebridSlug: Bool]) in services.filter { has[$0.slug] == true }.map(\.name).joined(separator: " + ") }
    let library = names(s.inLibrary), cached = names(s.cached)
    let seeders = torrent ? s.seeders.map { tr("{n} seeders", ["n": Int($0)]) } : nil
    var where_: String?
    if s.stream.opensPage { where_ = tr("External") }
    else if !library.isEmpty { where_ = tr("In your {providers} library", ["providers": library]) }
    else if !cached.isEmpty { where_ = tr("Cached on {providers}", ["providers": cached]) }
    else if center.isQueued(s) { where_ = tr("Queued on {provider}", ["provider": center.desk.fetcher?.name ?? tr("debrid")]) }
    else if torrent { where_ = services.isEmpty ? "P2P" : tr("Not cached yet") }
    return [where_, seeders].compactMap(\.self)
}
