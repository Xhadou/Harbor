import Foundation

/// One subtitle found online: from an add-on, or from OpenSubtitles' own.
public struct FoundSubtitle: Hashable, Sendable, Identifiable {
    public var url: String
    public var lang: String
    public var title: String
    /// Who had it, as the list names it.
    public var from: String
    public var release: String?
    public var format: String?
    public var hearingImpaired: Bool
    public var forced: Bool
    public var openSubtitles: Bool

    public var id: String { url }

    init?(_ o: JSON.Object, from: String, openSubtitles: Bool) {
        guard let url = o.string("url"), !url.isEmpty else { return nil }
        self.url = url
        self.from = from
        self.openSubtitles = openSubtitles
        lang = langKey(o.text("lang") ?? o.text("language"))
        release = [o.string("m"), o.string("release"), o.string("releaseName"), o.string("subName"), o.string("title")]
            .compactMap { $0?.trimmed }.first { $0.count > 3 && $0.contains(/[A-Za-z]{2,}/) }
        format = (o.string("SubFormat") ?? o.string("format"))?.lowercased()
        let words = [release, o.string("id"), o.string("lang"), url.substringAfterLast("/")].compactMap { $0 }.joined(separator: " ")
        hearingImpaired = o.bool("hearing_impaired") ?? o.bool("hearingImpaired") ?? o.bool("sdh") ?? words.contains(/(?i)\b(sdh|hi|hearing[ ._-]?impaired|cc)\b/.words)
        forced = o.bool("forced") ?? words.contains(/(?i)\bforced\b/.words)
        title = release ?? from
    }
}

/// Which online sources the profile searches (`subProvidersEnabled`).
public struct SubtitleSources: Hashable, Sendable {
    public var openSubtitles = true
    public var addons = true

    public init(settings: JSON.Object? = nil) {
        let on = settings?.object("subProvidersEnabled")
        openSubtitles = on?.bool("opensubtitles") ?? true
        addons = on?.bool("addons") ?? true
    }
}

public struct SubtitleSearch: Sendable {
    public static let openSubtitles = "https://opensubtitles-v3.strem.io"
    let http: HTTPClient
    let base: String

    public init(http: HTTPClient, openSubtitles: String = SubtitleSearch.openSubtitles) { self.http = http; base = openSubtitles }

    /// What an add-on or OpenSubtitles is asked for. `file` is the film's own name, which add-ons
    /// use to find the subtitle cut for it.
    public struct Ask: Hashable, Sendable {
        public var type: String
        public var id: String
        public var season: Int?
        public var episode: Int?
        public var file: String?
        public var size: Int64?
        public var hash: String?

        public init(type: String, id: String, season: Int? = nil, episode: Int? = nil, file: String? = nil, size: Int64? = nil, hash: String? = nil) {
            self.type = type; self.id = id; self.season = season; self.episode = episode; self.file = file; self.size = size; self.hash = hash
        }

        /// The IMDb form OpenSubtitles knows.
        var imdb: (type: String, id: String)? {
            guard let m = id.firstMatch(of: /^tt\d+/) else { return nil }
            guard type != "movie" else { return ("movie", String(m.0)) }
            guard let episode else { return ("series", id) }
            return ("series", "\(m.0):\(season ?? 1):\(episode)")
        }

        var extra: String {
            var parts: [String] = []
            func add(_ k: String, _ v: String?) {
                if let v, !v.isEmpty, let e = v.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.~"))) { parts.append("\(k)=\(e)") }
            }
            add("videoHash", hash)
            add("videoSize", size.map(String.init))
            add("filename", file)
            return parts.isEmpty ? "" : "/" + parts.joined(separator: "&")
        }
    }

    /// Everything the sources have, in batches as each answers.
    public func run(_ ask: Ask, addons: [Addon], sources: SubtitleSources) -> AsyncStream<[FoundSubtitle]> {
        AsyncStream { out in
            let work = Task {
                await withTaskGroup(of: [FoundSubtitle].self) { group in
                    if sources.openSubtitles, let i = ask.imdb {
                        group.addTask { await list("\(base)/subtitles/\(i.type)/\(i.id).json", from: "OpenSubtitles", openSubtitles: true) }
                    }
                    if sources.addons {
                        for a in addons where a.serves("subtitles", type: ask.type, id: ask.id) {
                            group.addTask { await list("\(a.base)/subtitles/\(ask.type)/\(ask.id)\(ask.extra).json", from: a.name, openSubtitles: false) }
                        }
                    }
                    for await some in group { out.yield(some) }
                }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    private func list(_ url: String, from: String, openSubtitles: Bool) async -> [FoundSubtitle] {
        guard let r = try? await http.send(HTTPRequest("GET", url)), r.ok else { return [] }
        return (r.json?["subtitles"]?.array ?? []).compactMap { $0.object.flatMap { FoundSubtitle($0, from: from, openSubtitles: openSubtitles) } }
    }

    /// One list of them all: the profile's languages first, then by how well the release fits.
    public static func ranked(_ all: [FoundSubtitle], langs: [String], film: ReleaseTags) -> [(subtitle: FoundSubtitle, fit: ReleaseTags.Fit)] {
        var seen = Set<String>()
        return all.filter { seen.insert($0.url).inserted && !$0.url.hasPrefix("file:") }
            .map { ($0, film.fit($0.release ?? "")) }
            .enumerated()
            .sorted { a, b in
                let la = langs.firstIndex(of: a.element.0.lang) ?? .max, lb = langs.firstIndex(of: b.element.0.lang) ?? .max
                if la != lb { return la < lb }
                let fa = a.element.1, fb = b.element.1
                if fa.confidence != fb.confidence { return fa.confidence > fb.confidence }
                if fa.sourceRank != fb.sourceRank { return fa.sourceRank > fb.sourceRank }
                return fa.score != fb.score ? fa.score > fb.score : a.offset < b.offset
            }
            .map { ($0.element.0, $0.element.1) }
    }
}
