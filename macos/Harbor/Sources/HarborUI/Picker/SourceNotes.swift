import HarborKit
import SwiftUI

// What is said of a source and of a search for one, on the Mac and the phone.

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

extension DebridDesk.Trouble {
    @MainActor var words: String {
        let name = ["name": slug.name]
        return switch code {
        case "traffic-limit": tr("{name} is over its traffic or fair-use limit right now.", name)
        case "rate-limited": tr("{name} is rate-limiting Harbor right now.", name)
        case "unauthorized": tr("{name} rejected your API key.", name)
        case "not-premium": tr("Your {name} subscription looks expired.", name)
        case "upstream-unavailable": tr("{name} is temporarily unavailable (server error).", name)
        default: tr("{name} returned an error ({code}).", ["name": slug.name, "code": code])
        }
    }
}

extension SourcesRequest {
    var art: String? { episode?.thumbnail ?? title.backdrop }
    var episodeLine: String? { episode.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) + " · \($0.label)" } }

    /// With what the title's details add.
    func filled(_ meta: Meta?) -> SourcesRequest {
        guard let meta else { return self }
        var r = self
        r.episode = r.episode ?? meta.videos.first { $0.id == r.videoId }
        r.title.genres = r.title.genres.isEmpty ? meta.genres : r.title.genres
        r.title.background = r.title.background ?? meta.background
        r.title.logo = r.title.logo ?? meta.logo
        r.title.releaseInfo = r.title.releaseInfo ?? meta.releaseInfo
        return r
    }
}

extension AppModel {
    /// Installs the addon at `link`, however it was written. What to say: why it wasn't, or that it finds no streams.
    func addSource(_ link: String) async -> (added: Bool, words: String?) {
        guard let url = AddonManager.normalise(link) else { return (false, tr("Paste a stremio:// link or an https://…/manifest.json URL.")) }
        guard let a = await extras.addons.read(url) else { return (false, tr("Couldn't read that addon URL.")) }
        if center.shelf == nil { await readShelf() }
        guard await extras.addons.apply(a, managed: nil) != nil else { return (false, tr("Install failed.")) }
        return (true, Stremio.addonOf(a)?.has("stream") == true ? nil : tr("{name} was added, but it does not find streams. Add one that does.", ["name": AddonManager.nameOf(a)]))
    }

    /// Nobody to ask for a source: no addon that finds streams, and no service with a library.
    var findsNothing: Bool { !(addons + pluginAddons).contains(where: \.givesStreams) && extras.debrids.desk.services.isEmpty }
}
