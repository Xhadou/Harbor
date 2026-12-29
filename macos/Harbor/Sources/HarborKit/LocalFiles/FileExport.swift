import Foundation

/// Kodi's .nfo and the artwork written beside a file, or beside a show's (local-library/export.ts).
public struct FileExport: Sendable {
    /// Settings' `nfoPosterSize`, `nfoBackdropSize` and `nfoLogoSize`, in TMDB's widths.
    public struct Sizes: Hashable, Sendable {
        public var poster = "w500", backdrop = "w1280", logo = "w500"
        public init(settings s: JSON.Object?) {
            poster = s?.content("nfoPosterSize") ?? poster; backdrop = s?.content("nfoBackdropSize") ?? backdrop; logo = s?.content("nfoLogoSize") ?? logo
        }
    }

    public enum Failure: Error, Hashable, Sendable { case noKey, unidentified, noDetails, unwritable }

    private let browsing: Browsing
    private let sizes: Sizes
    private let pictures: Pictures
    private let http: HTTPClient

    public init(browsing: Browsing, settings: JSON.Object?, http: HTTPClient = URLSessionHTTP()) {
        self.browsing = browsing; self.http = http
        sizes = Sizes(settings: settings)
        pictures = Pictures(settings?.strings("tmdbImageLangs") ?? ["English", "Original"])
    }

    /// Of a film's file, or of all the episodes of a show. What was written of its artwork comes back.
    public func write(_ files: [LocalFile]) async throws -> LocalFile.Art {
        guard browsing.tmdb.hasKey else { throw Failure.noKey }
        guard let head = files.first(where: { $0.tmdbId != nil }), let id = head.tmdbId else { throw Failure.unidentified }
        let show = head.type == .show
        guard let page = try? await browsing.tmdb.get("\(show ? "tv" : "movie")/\(id)", [
            "append_to_response": "credits,aggregate_credits,external_ids,images", "include_image_language": pictures.asked,
        ]) else { throw Failure.noDetails }
        let about = About(page, id: id, show: show, pictures: pictures)
        return show ? try await writeShow(files, about) : try await writeFilm(head, about)
    }

    private func writeFilm(_ f: LocalFile, _ about: About) async throws -> LocalFile.Art {
        let (folder, stem) = Beside.parts(f.path)
        try put(about.film(sizes), "\(stem).nfo", in: folder)
        return await artwork(about, named: "\(stem)-", in: folder)
    }

    private func writeShow(_ files: [LocalFile], _ about: About) async throws -> LocalFile.Art {
        let root = Self.showFolder(files[0].path)
        try put(about.show(sizes), "tvshow.nfo", in: root)
        let art = await artwork(about, named: "", in: root)
        for s in about.seasons where s.number >= 1 {
            _ = await fetch(s.poster, sizes.poster, String(format: "season%02d-poster", s.number), or: "jpg", in: root)
        }
        var seasons: [Int: [JSON.Object]] = [:]
        for f in files {
            let season = f.season ?? 0
            if seasons[season] == nil {
                seasons[season] = (try? await browsing.tmdb.get("tv/\(about.id)/season/\(season)"))?.array("episodes")?.compactMap(\.object) ?? []
            }
            let (folder, stem) = Beside.parts(f.path)
            try? put(about.episode(f, seasons[season]?.first { $0.int("episode_number") == f.episode }), "\(stem).nfo", in: folder)
        }
        return art
    }

    /// Above a folder that is only a season of it.
    static func showFolder(_ path: String) -> String {
        let folder = Beside.parts(path).folder as NSString
        return JSRegex(#"^(specials|s\d{1,2}|season[\s._-]*\d{1,2})$"#, "i").test(folder.lastPathComponent) ? folder.deletingLastPathComponent : folder as String
    }

    private func put(_ text: String, _ name: String, in folder: String) throws {
        do { try Data(text.utf8).write(to: URL(filePath: folder).appending(path: name), options: .atomic) } catch { throw Failure.unwritable }
    }

    private func artwork(_ a: About, named: String, in folder: String) async -> LocalFile.Art {
        await LocalFile.Art(poster: fetch(a.poster, sizes.poster, named + "poster", or: "jpg", in: folder),
                            logo: fetch(a.logo, sizes.logo, named + "clearlogo", or: "png", in: folder),
                            backdrop: fetch(a.backdrop, sizes.backdrop, named + "fanart", or: "jpg", in: folder))
    }

    private func fetch(_ picture: String?, _ size: String, _ name: String, or ending: String, in folder: String) async -> String? {
        guard let picture, let got = try? await http.send(HTTPRequest("GET", tmdbImage(picture, size))), got.ok, !got.body.isEmpty else { return nil }
        let own = (picture as NSString).pathExtension.lowercased()
        let to = URL(filePath: folder).appending(path: "\(name).\(own.isEmpty ? ending : own)")
        return (try? got.body.write(to: to, options: .atomic)).map { to.path(percentEncoded: false) }
    }

    /// Which language's picture is taken: those of the setting, then the title's own, then one
    /// without words (tmdb-image-lang.ts).
    struct Pictures: Sendable {
        private let chosen: [String]
        init(_ names: [String]) {
            let codes = names.compactMap { n in n.lowercased() == "original" ? "" : Self.code(n) }
            chosen = codes.isEmpty ? ["en", ""] : codes
        }
        private static func code(_ n: String) -> String? { n.count == 2 ? n.lowercased() : Locale.LanguageCode.isoLanguageCodes.first { Locale(identifier: "en").localizedString(forLanguageCode: $0.identifier)?.lowercased() == n.lowercased() }?.identifier(.alpha2) }

        var asked: String { (chosen.filter { !$0.isEmpty } + ["null"]).joined(separator: ",") }

        func best(_ list: [JSON]?, original: String?) -> String? {
            let order = chosen.flatMap { $0.isEmpty ? [original ?? "", ""] : [$0] } + [original ?? "", ""]
            func rank(_ o: JSON.Object) -> Int { order.firstIndex(of: o.content("iso_639_1") ?? "") ?? order.count }
            return Self.top(list) { rank($0) }
        }

        static func top(_ list: [JSON]?, _ rank: (JSON.Object) -> Int = { _ in 0 }) -> String? {
            (list ?? []).compactMap(\.object).map { ($0, rank($0), $0.double("vote_average") ?? 0) }.min { ($0.1, -$0.2) < ($1.1, -$1.2) }?.0.content("file_path")
        }
    }

    // MARK: The texts

    struct About {
        let id: Int
        let page: JSON.Object
        let isShow: Bool
        let poster: String?, backdrop: String?, logo: String?
        let seasons: [(number: Int, poster: String?)]

        init(_ page: JSON.Object, id: Int, show: Bool, pictures: Pictures) {
            self.page = page; self.id = id; isShow = show
            let images = page.object("images"), original = page.content("original_language")
            poster = pictures.best(images?.array("posters"), original: original) ?? page.content("poster_path")
            logo = pictures.best(images?.array("logos"), original: original)
            backdrop = Pictures.top(images?.array("backdrops")) ?? page.content("backdrop_path")
            seasons = (page.array("seasons") ?? []).compactMap(\.object).compactMap { s in s.int("season_number").map { ($0, s.content("poster_path")) } }
        }

        private var title: String { page.content(isShow ? "name" : "title") ?? "" }
        private var original: String { page.content(isShow ? "original_name" : "original_title") ?? title }
        private var date: String? { page.content(isShow ? "first_air_date" : "release_date") }
        private var imdb: String? { page.content("imdb_id") ?? page.object("external_ids")?.content("imdb_id") }

        private func names(_ key: String) -> [String] { (page.array(key) ?? []).compactMap { $0.object?.content("name") } }

        private var ratings: [String?] {
            guard let r = page.double("vote_average"), r > 0 else { return [] }
            return ["  <ratings>", #"    <rating default="true" max="10" name="themoviedb">"#, "      <value>\(String(format: "%.1f", r))</value>",
                    "      <votes>\(page.int("vote_count") ?? 0)</votes>", "    </rating>", "  </ratings>"]
        }

        private func thumbs(_ s: Sizes) -> [String?] {
            [poster.map { #"  <thumb aspect="poster">\#(safe(tmdbImage($0, s.poster)))</thumb>"# }]
                + (isShow ? seasons.map { n in n.poster.map { #"  <thumb aspect="poster" season="\#(n.number)" type="season">\#(safe(tmdbImage($0, s.poster)))</thumb>"# } } : [])
                + [backdrop.map { "  <fanart>\n    <thumb>\(safe(tmdbImage($0, s.backdrop)))</thumb>\n  </fanart>" },
                   logo.map { #"  <thumb aspect="clearlogo">\#(safe(tmdbImage($0, s.logo)))</thumb>"# }]
        }

        private var makers: [String?] {
            names("genres").map { tag("genre", $0) } + ((isShow ? names("networks") : []) + names("production_companies")).map { tag("studio", $0) }
                + names("production_countries").map { tag("country", $0) }
        }

        private var actors: [String?] {
            let all = page.object("aggregate_credits")?.array("cast") ?? []
            return (all.isEmpty ? page.object("credits")?.array("cast") ?? [] : all).compactMap(\.object).prefix(20).flatMap { a -> [String?] in
                let id = a.int("id") ?? 0
                return ["  <actor>", "  " + tag("name", a.content("name") ?? "")!, "  " + tag("role", a.content("character") ?? a.array("roles")?.first?.object?.content("character") ?? "")!,
                        a.content("profile_path").map { "    <thumb>\(safe(tmdbImage($0, "h632")))</thumb>" },
                        "    <profile>https://www.themoviedb.org/person/\(id)</profile>", "    <tmdbid>\(id)</tmdbid>", "  </actor>"]
            }
        }

        private static let writing: Set<String> = ["Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story", "Original Series Creator"]

        /// Everyone once, with their number at TMDB.
        private func crew(_ element: String, _ job: (String) -> Bool) -> [String?] {
            var seen: Set<Int> = []
            return (page.object("credits")?.array("crew") ?? []).compactMap(\.object).compactMap { c in
                guard let id = c.int("id"), let name = c.content("name"), job(c.content("job") ?? ""), seen.insert(id).inserted else { return nil }
                return #"  <\#(element) tmdbid="\#(id)">\#(safe(name))</\#(element)>"#
            }
        }

        func film(_ s: Sizes) -> String {
            let plot = page.content("overview") ?? ""
            return whole([Self.first, "<movie>", tag("title", title), tag("originaltitle", original), tag("year", date.map { String($0.prefix(4)) })] + ratings
                + [tag("plot", plot), tag("outline", plot), tag("tagline", page.content("tagline")), tag("runtime", page.int("runtime").flatMap { $0 > 0 ? String($0) : nil })]
                + thumbs(s) + [tag("id", imdb), tag("tmdbid", String(id)), #"  <uniqueid type="tmdb" default="false">\#(id)</uniqueid>"#,
                               imdb.map { #"  <uniqueid type="imdb" default="true">\#(safe($0))</uniqueid>"# }, tag("premiered", date), tag("status", page.content("status"))]
                + makers + crew("director") { $0 == "Director" } + crew("credits") { Self.writing.contains($0) } + actors + ["</movie>"])
        }

        func show(_ s: Sizes) -> String {
            whole([Self.first, "<tvshow>", tag("title", title), tag("originaltitle", original), tag("showtitle", title), tag("year", date.map { String($0.prefix(4)) })] + ratings
                + [tag("plot", page.content("overview") ?? ""), tag("tagline", page.content("tagline"))] + thumbs(s)
                + [tag("imdbid", imdb), tag("tmdbid", String(id)), #"  <uniqueid type="tmdb" default="true">\#(id)</uniqueid>"#,
                   imdb.map { #"  <uniqueid type="imdb" default="false">\#(safe($0))</uniqueid>"# }, tag("premiered", date), tag("status", page.content("status"))]
                + makers + actors + [tag("season", page.int("number_of_seasons").map(String.init)), tag("episode", page.int("number_of_episodes").map(String.init)), "</tvshow>"])
        }

        func episode(_ f: LocalFile, _ e: JSON.Object?) -> String {
            func over(_ key: String) -> String? { e?.double(key).flatMap { $0 > 0 ? String(format: key == "runtime" ? "%.0f" : "%.1f", $0) : nil } }
            return whole([Self.first, "<episodedetails>", tag("title", e?.content("name") ?? f.episode.map { "Episode \($0)" } ?? f.title), tag("showtitle", title),
                          tag("season", f.season.map(String.init)), tag("episode", f.episode.map(String.init)), tag("plot", e?.content("overview")), tag("aired", e?.content("air_date")),
                          tag("rating", over("vote_average")), tag("runtime", over("runtime")), e?.int("id").map { #"  <uniqueid type="tmdb" default="true">\#($0)</uniqueid>"# },
                          #"  <uniqueid type="tmdbshow" default="false">\#(id)</uniqueid>"#, tag("showimdbid", imdb), "</episodedetails>"])
        }

        private static let first = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
        private func whole(_ lines: [String?]) -> String { lines.compactMap { $0 }.joined(separator: "\n") }
        private func tag(_ name: String, _ value: String?) -> String? { value.map { "  <\(name)>\(safe($0))</\(name)>" } }
        private func safe(_ s: String) -> String {
            // Kodi can't read the control characters XML has no place for.
            String(s.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\t" }).replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&apos;")
        }
    }
}
