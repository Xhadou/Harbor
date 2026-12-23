import Foundation

/// The viewer's own torrents at a service that hold the title asked for (streams/library.ts). They
/// stand in the list beside the addons' sources, as "[RD+] Real-Debrid Library".
public enum DebridLibrary {
    public struct Query: Sendable {
        public var isMovie: Bool
        public var title: String
        public var year: Int?
        public var season: Int?
        public var episode: Int?
        public init(isMovie: Bool, title: String, year: Int? = nil, season: Int? = nil, episode: Int? = nil) {
            self.isMovie = isMovie; self.title = title; self.year = year; self.season = season; self.episode = episode
        }

        /// An anime listing numbers its seasons its own way, so only the episode is held against a file.
        public init(_ a: StreamChoices.Asked) {
            let own = !a.id.hasPrefix("tt") && !a.id.hasPrefix("tmdb:")
            self.init(isMovie: a.type == "movie", title: a.name, year: a.year, season: own ? nil : a.season, episode: a.episode)
        }
    }

    public static func streams(_ entries: [DebridEntry], for q: Query) -> [AddonStream] {
        entries.compactMap { e in e.hash.isEmpty ? nil : match(e, q).map { stream(e, at: $0.file) } }
    }

    private struct Match { var file: Int? }
    private struct Read { var title: String, season: Int?, episode: Int?, year: Int? }

    private static func read(_ s: String) -> Read {
        let p = PTT.parse(JSHaystack(s))
        return Read(title: String(decoding: p.title, as: UTF16.self), season: p.season, episode: p.episode, year: p.year)
    }

    private static let film = JSRegex(#"\.(mkv|mp4|avi|mov|m4v|webm|ts|flv|wmv|m2ts|mpg|mpeg|ogv|3gp)(\?|#|$)"#, "i")
    private static let extra = JSRegex(
        #"(?:^|[^a-z0-9])(?:ncop|nced|creditless|opening|ending|preview|trailer|extra|special|sample|menu|bonus|interview|making|scan|booklet|ost)(?:[^a-z0-9]|$)"#, "i")

    private static func match(_ e: DebridEntry, _ q: Query) -> Match? {
        for (i, f) in (e.files ?? []).enumerated() where film.test(f.name) && fits(f.name, q) { return Match(file: i) }
        if fits(e.name, q) { return Match(file: nil) }
        return byPlace(e, q)
    }

    private static func fits(_ text: String, _ q: Query) -> Bool {
        let r = read(text)
        if q.isMovie, let want = q.year, let has = r.year, abs(has - want) > 1 { return false }
        if let want = q.season, r.season != want, !q.isMovie || r.season != nil { return false }
        if let want = q.episode, let has = r.episode, has != want { return false }
        if !q.isMovie, q.season != nil || q.episode != nil, r.season == nil, r.episode == nil { return false }
        return sameTitle(q.title, r.title)
    }

    private static func sameTitle(_ a: String, _ b: String) -> Bool {
        let a = plain(a), b = plain(b)
        return a.utf16.count >= 2 && b.utf16.count >= 2 && (b.contains(a) || a.contains(b))
    }

    /// A season whose files say no number: the episode is the one at its place, unless something names another season.
    private static func byPlace(_ e: DebridEntry, _ q: Query) -> Match? {
        guard !q.isMovie, let episode = q.episode, let files = e.files, files.count >= 2 else { return nil }
        let texts = ([e.name] + files.map(\.name)).map(read)
        guard texts.contains(where: { sameTitle(q.title, $0.title) }) else { return nil }
        if let season = q.season, texts.contains(where: { $0.season != nil && $0.season != season }) { return nil }
        let films = files.enumerated().filter { film.test($0.element.name) && !extra.test($0.element.name) }
            .sorted { $0.element.name.compare($1.element.name, options: [.numeric, .caseInsensitive, .diacriticInsensitive]) == .orderedAscending }
        guard films.count >= 2, films.indices.contains(episode - 1) else { return nil }
        return Match(file: films[episode - 1].offset)
    }

    private static let marks = Set(" \t\n\r\u{a0}.-_()[]:;,!?'\"‘’“”–—".unicodeScalars)

    private static func plain(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars where !marks.contains(u) { out.append(u) }
        return String(out)
    }

    private static func stream(_ e: DebridEntry, at file: Int?) -> AddonStream {
        var s = AddonStream(addonId: "\(e.slug.rawValue)-library", addonName: "\(e.slug.name) Library")
        let i = file ?? 0
        s.name = e.files.flatMap { $0.indices.contains(i) ? $0[i].name : nil } ?? e.name
        s.title = "[\(e.slug.rawValue.uppercased())+] \(e.slug.name) Library"
        s.infoHash = e.hash
        s.fileIdx = file.map(Double.init)
        return s
    }
}
