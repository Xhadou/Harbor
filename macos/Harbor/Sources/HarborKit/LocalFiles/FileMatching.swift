import Foundation

/// What TMDB says a file's name is.
public struct FileMatch: Hashable, Sendable {
    public var tmdbId: Int
    public var imdbId: String?
    public var title: String?
    public var year: Int?
    public var poster: String?
    public var rating: Double?
    public var runtime: Double?
    public var isAnime = false
    public var genres: [String]?
}

extension Browsing {
    /// The first TMDB finds (scan.ts tmdbLookup), or the one of exactly this name and year where it
    /// put another before it, with what its page says.
    public func match(_ title: String, year: Int?, show: Bool) async -> FileMatch? {
        let kind = show ? "tv" : "movie"
        var asked = ["query": title]
        if let year { asked[show ? "first_air_date_year" : "year"] = String(year) }
        let found = ((try? await tmdb.get("search/\(kind)", asked))?.array("results") ?? []).compactMap(\.object)
        func came(_ o: JSON.Object) -> Int? { (o.content("release_date") ?? o.content("first_air_date")).flatMap { Int($0.prefix(4)) } }
        let exact = year.flatMap { y in found.first { came($0) == y && ($0.content("title") ?? $0.content("name"))?.lowercased() == title.lowercased() } }
        guard let top = exact ?? found.first, let id = top.int("id") else { return nil }
        let page = try? await tmdb.get("\(kind)/\(id)", ["append_to_response": "external_ids"])
        let genres = (page?.array("genres") ?? []).compactMap(\.object), names = genres.compactMap { $0.content("name")?.trimmed }
        func over(_ d: Double?) -> Double? { d.flatMap { $0 > 0 ? $0 : nil } }
        return FileMatch(
            tmdbId: id, imdbId: (page?.content("imdb_id") ?? page?.object("external_ids")?.content("imdb_id")).flatMap { $0.hasPrefix("tt") ? $0 : nil },
            title: top.content("title") ?? top.content("name"), year: came(top),
            poster: top.content("poster_path").map { tmdbImage($0, "w342") }, rating: over(page?.double("vote_average")) ?? over(top.double("vote_average")),
            runtime: over(show ? page?.array("episode_run_time")?.first?.looseDouble : page?.double("runtime")),
            isAnime: (top.array("genre_ids") ?? []).contains { $0.looseInt == 16 } || genres.contains { $0.int("id") == 16 }, genres: names.isEmpty ? nil : names)
    }
}

/// Found files made into entries (scan.ts).
public struct FileMatching: Sendable {
    /// Settings' `localScanMode`.
    public enum Mode: String, Sendable { case tmdb, nfo }
    public typealias Lookup = @Sendable (_ title: String, _ year: Int?, _ show: Bool) async -> FileMatch?

    /// Nil without a TMDB key.
    let lookup: Lookup?
    let now: Int

    public init(lookup: Lookup?, now: Int = Int(Date().timeIntervalSince1970 * 1000)) { self.lookup = lookup; self.now = now }

    /// How many of the files have a .nfo to go by.
    public static func notes(_ found: [FolderScan.Found]) -> Int {
        let beside = Beside()
        return found.count { beside.notes(of: $0.path) != nil }
    }

    public func entry(_ f: FolderScan.Found, _ mode: Mode, folder: String?) async -> LocalFile {
        let name = FileName(f.filename)
        var e = LocalFile(path: f.path, filename: f.filename, title: name.title, type: name.isShow ? .show : .movie, addedAt: now)
        e.year = name.year; e.resolution = name.resolution; e.size = f.size
        e.season = name.season; e.episode = name.episode; e.episodeEnd = name.episodeEnd
        e.folder = folder; e.source = mode.rawValue
        e.subtitlePaths = f.subtitles.isEmpty ? nil : f.subtitles
        if mode == .nfo { await fromNotes(&e, name) } else { await fromTmdb(&e, name) }
        return e
    }

    private func fromTmdb(_ e: inout LocalFile, _ name: FileName) async {
        guard let lookup else { return }
        let m = await lookup(name.title, name.year, name.isShow)
        guard let m else { e.needsReview = true; return }
        e.rating = m.rating; e.runtime = m.runtime; e.genres = m.genres; e.poster = m.poster
        e.tmdbId = m.tmdbId; e.imdbId = m.imdbId; e.isAnime = m.isAnime ? true : nil
        if Self.isDoubtful(name, m) { e.needsReview = true } else {
            e.title = m.title?.trimmed.nilIfBlank ?? name.title
            e.year = m.year ?? name.year
        }
    }

    private func fromNotes(_ e: inout LocalFile, _ name: FileName) async {
        let (own, show, files) = Self.read(e.path, name)
        let about = name.isShow ? show : own
        let named = name.isShow ? about?.title ?? own?.showTitle : own?.title
        e.title = named ?? name.title
        e.year = about?.year ?? name.year
        e.tmdbId = about?.tmdbId; e.imdbId = about?.imdbId
        e.rating = about?.rating; e.runtime = about?.runtime
        e.genres = about?.genres ?? own?.genres
        e.localArt = LocalFile.Art(poster: files.poster ?? about?.art.poster, logo: files.logo ?? about?.art.logo, backdrop: files.backdrop ?? about?.art.backdrop).some
        // The notes are right; TMDB fills in what they leave out.
        if e.tmdbId == nil, let m = await lookup?(e.title, e.year, name.isShow) {
            e.tmdbId = m.tmdbId; e.imdbId = e.imdbId ?? m.imdbId
            if e.localArt?.poster == nil { e.poster = m.poster }
            e.rating = e.rating ?? m.rating; e.runtime = e.runtime ?? m.runtime; e.genres = e.genres ?? m.genres
            e.isAnime = m.isAnime ? true : nil
            if named == nil, let title = m.title?.trimmed.nilIfBlank { e.title = title }
        }
        if e.tmdbId == nil, e.imdbId == nil, e.localArt?.poster == nil { e.needsReview = true }
    }

    private static func read(_ path: String, _ name: FileName) -> (own: FileNotes?, show: FileNotes?, art: LocalFile.Art) {
        let beside = Beside()
        return (beside.read(beside.notes(of: path)), name.isShow ? beside.read(beside.showNotes(of: path)) : nil,
                name.isShow ? beside.showArt(of: path, season: name.season) : beside.art(of: path))
    }

    /// Another year, or not one word in common: someone should look at it.
    static func isDoubtful(_ name: FileName, _ m: FileMatch) -> Bool {
        if let a = name.year, let b = m.year, abs(a - b) > 1 { return true }
        func words(_ s: String?) -> Set<Substring> { Set((s ?? "").lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.filter { $0.count > 1 }) }
        let a = words(name.title), b = words(m.title)
        return !a.isEmpty && !b.isEmpty && a.isDisjoint(with: b)
    }
}

/// Asks about each name once: a show's files all have the same.
public actor OnceMatched {
    private let browsing: Browsing
    private var asked: [String: Task<FileMatch?, Never>] = [:]

    public init(_ browsing: Browsing) { self.browsing = browsing }

    public func match(_ title: String, _ year: Int?, _ show: Bool) async -> FileMatch? {
        let key = "\(show)|\(year ?? 0)|\(title.lowercased())"
        let task = asked[key] ?? Task { [browsing] in await browsing.match(title, year: year, show: show) }
        asked[key] = task
        return await task.value
    }
}
