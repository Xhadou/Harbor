import HarborKit
import SwiftUI

// What is said of a source and of a search for one, on the Mac and the phone.

/// Where a source would come from, in words (modern-row.tsx `Availability`), and how many share it.
@MainActor
func sourceNotes(_ s: ParsedStream, _ center: DebridCenter) -> [String] {
    let start = SourceStart(s, center)
    return [start.held ?? (start.kind == .link ? nil : start.words), start.seeders].compactMap(\.self)
}

/// How soon a source plays, which is what tells two of the same quality apart.
struct SourceStart: Equatable {
    /// A debrid service has it, it is a link that plays, it has been asked for, it must come first, or from others, or it is a page.
    enum Kind { case held, link, queued, waits, peers, page }
    let kind: Kind
    /// "Instant", "Not cached yet", "P2P".
    let words: String
    /// "Cached on TorBox": who has it.
    let held: String?
    let seeders: String?

    var atOnce: Bool { kind == .held || kind == .link }
    var symbol: String {
        switch kind { case .held, .link: "bolt.fill"; case .queued: "clock.fill"; case .waits: "arrow.down.circle"; case .peers: "point.3.connected.trianglepath.dotted"; case .page: "arrow.up.forward" }
    }

    @MainActor init(_ s: ParsedStream, _ center: DebridCenter) {
        self.init(s, services: center.desk.services.map { ($0.slug, $0.name) }, queuedOn: center.isQueued(s) ? center.desk.fetcher?.name ?? tr("debrid") : nil)
    }

    /// `services`: those the profile has a key for.
    @MainActor init(_ s: ParsedStream, services: [(slug: DebridSlug, name: String)], queuedOn: String?) {
        let names = { (has: [DebridSlug: Bool]) in services.filter { has[$0.slug] == true }.map(\.name).joined(separator: " + ") }
        let library = names(s.inLibrary), cached = names(s.cached)
        // An addon's own link says how many share it as well, where it comes from a torrent.
        seeders = s.stream.opensPage ? nil : s.seeders.map { tr("{n} seeders", ["n": Int($0)]) }
        held = !library.isEmpty ? tr("In your {providers} library", ["providers": library]) : !cached.isEmpty ? tr("Cached on {providers}", ["providers": cached]) : nil
        if s.stream.opensPage { kind = .page; words = tr("External") }
        else if held != nil { kind = .held; words = tr("Instant") }
        else if let queuedOn { kind = .queued; words = tr("Queued on {provider}", ["provider": queuedOn]) }
        else if StreamCached.isCached(s, []) { kind = .link; words = tr("Instant") }
        else if TorrentSource(s.stream) != nil, services.isEmpty { kind = .peers; words = "P2P" }
        else { kind = .waits; words = tr("Not cached yet") }
    }
}

/// The word for it with its sign: green for what plays at once.
struct StartMark: View {
    let start: SourceStart
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: start.symbol).imageScale(.small)
            Text(start.words)
        }
        .fontWeight(.semibold).foregroundStyle(start.atOnce ? Color(hex: 0x5EE0A0) : .white.opacity(0.75)).lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }
}

extension ParsedStream {
    /// The file it is, or what its addon calls it.
    var fileTitle: String? {
        [stream.behaviorHints?.filename, stream.title?.split(separator: "\n").first.map(String.init), stream.description?.split(separator: "\n").first.map(String.init)]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    /// The same, to be broken after its dots and not inside its words; its ending stays with it.
    var fileLines: String? {
        fileTitle.map { t in t.lastIndex(of: ".").map { String(t[..<$0]).replacing(".", with: ".\u{200B}") + t[$0...] } ?? t }
    }

    /// All its addon says of it, as it wrote it.
    var fullWords: String {
        var out: [String] = []
        for t in [stream.name, stream.title, stream.description, stream.behaviorHints?.filename].compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) }) where !t.isEmpty && !out.contains(where: { $0.contains(t) }) { out.append(t) }
        return out.joined(separator: "\n")
    }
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
