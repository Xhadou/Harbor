import Foundation

/// Subtitles kept in a folder on this Mac (`localSubtitleFolder`), found for the film that plays
/// (local-subtitle-matching.ts): by the film's name and episode in the file's name, or in the
/// folders it lies in.
public struct SubtitleFolder: Sendable {
    public struct Film: Hashable, Sendable {
        public var titles: [String]
        public var year: Int?
        public var season: Int?
        public var episode: Int?
        /// Counted through the whole show, as anime files often are.
        public var absolute: Int?
        public var isMovie: Bool
        /// The source's own file name: a subtitle of the same name is its own.
        public var file: String?

        public init(titles: [String], year: Int? = nil, season: Int? = nil, episode: Int? = nil, absolute: Int? = nil, isMovie: Bool, file: String? = nil) {
            self.titles = titles; self.year = year; self.season = season; self.episode = episode; self.absolute = absolute
            self.isMovie = isMovie; self.file = file
        }
    }

    public struct Match: Hashable, Sendable {
        public var path: String
        /// A language key, where the name says one.
        public var lang: String?
        public var forced: Bool
        var strength: Int

        public var name: String { path.substringAfterLast("/").replacing(/\.[^.]+$/, with: "") }
    }

    /// Every subtitle under `folder`, the nearest folders first; links are not followed.
    public static func scan(_ folder: String, deep: Int = 8, most: Int = 20_000) -> [String] {
        let root = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
        var level = [root], out: [String] = [], folders = 0
        for _ in 0...deep {
            var next: [URL] = []
            for dir in level {
                folders += 1
                if folders > 2048 || out.count >= most || Task.isCancelled { return out }
                let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
                let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
                for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    let v = try? item.resourceValues(forKeys: Set(keys))
                    if v?.isSymbolicLink == true { continue }
                    if v?.isDirectory == true { next.append(item) } else if ["ass", "srt", "ssa", "vtt", "sub"].contains(item.pathExtension.lowercased()) { out.append(item.path) }
                }
            }
            level = next
            if level.isEmpty { break }
        }
        return out
    }

    /// The ones that belong to this film: its languages first, then those whose name says least
    /// about a language, the surest names before the rest.
    public static func matches(_ paths: [String], film: Film, langs: [String], root: String) -> [Match] {
        let names = Set(film.titles.map(words).filter { !$0.isEmpty })
        let own = film.file.map { words(stem($0.substringAfterLast("/"))) } ?? []
        let rootParts = root.split(separator: "/").count
        return paths.compactMap { path -> Match? in
            let parts = path.split(separator: "/").map(String.init)
            let folders = Array(parts.dropLast().dropFirst(rootParts))
            guard let strength = strength(of: parts.last ?? "", in: folders, film: film, names: names, own: own) else { return nil }
            let name = stem(parts.last ?? "")
            return Match(path: path, lang: lang(name) ?? folders.last.flatMap(lang(folder:)), forced: name.contains(/(?i)(^|[^a-z0-9])forced([^a-z0-9]|$)/), strength: strength)
        }
        .enumerated()
        .sorted { a, b in
            let ra = rank(a.element.lang, langs), rb = rank(b.element.lang, langs)
            if ra != rb { return ra < rb }
            return a.element.strength != b.element.strength ? a.element.strength > b.element.strength : a.offset < b.offset
        }
        .map(\.element)
    }

    private static func rank(_ lang: String?, _ langs: [String]) -> Int {
        guard let lang else { return langs.count }
        return langs.firstIndex(of: lang) ?? langs.count + 1
    }

    // MARK: Names

    static func stem(_ name: String) -> String { name.replacing(/\.(ass|srt|ssa|vtt|sub|mkv|mp4|avi|m4v|webm|ts|mov)$/.ignoresCase(), with: "") }

    /// Letters and digits only, small, without accents: how two spellings of a name are compared.
    static func words(_ s: String) -> [String] {
        s.replacing("&", with: " and ").folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
            .replacing(/['’]/, with: "")
            .split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// The words after the title, when `name` starts with one of the film's names.
    private static func after(_ name: String, _ titles: Set<[String]>) -> [String]? {
        for candidate in [name, name.replacing(/^(\s*(\[[^\]]+\]|【[^】]+】))+/, with: "")] {
            let w = words(candidate)
            if let t = titles.filter({ w.starts(with: $0) }).max(by: { $0.count < $1.count }) { return Array(w.dropFirst(t.count)) }
        }
        return nil
    }

    private static func strength(of file: String, in folders: [String], film: Film, names: Set<[String]>, own: [String]) -> Int? {
        let name = stem(file)
        let w = words(name)
        // "Film.2020.1080p.en.srt" beside "Film.2020.1080p.mkv".
        if own.count > 2, w.starts(with: own), tagsOnly(Array(w.dropFirst(own.count))) { return 3 }
        let rest = after(name, names)
        let underTitle = folders.contains { f in after(f, names).map { isRelease($0, year: film.year) || season(in: f) != nil } ?? false }
        if film.isMovie {
            if let rest { return isRelease(rest, year: film.year) && numbers(name) == nil ? 2 : nil }
            guard underTitle else { return nil }
            let bare = w.first.map { ["subtitle", "subtitles", "sub", "subs"].contains($0) } == true ? Array(w.dropFirst()) : w
            return tagsOnly(bare) ? 1 : nil
        }
        guard let episode = film.episode, rest != nil || underTitle else { return nil }
        // Another show of a longer name: what follows the title has to be about the episode.
        if let rest, let first = rest.first, !first.contains(/\d/), !isRelease(rest, year: film.year), numbers(name) == nil { return nil }
        if let n = numbers(name) {
            guard n.last == n.first else { return nil }
            return n.season == film.season ?? 1 && n.first == episode ? (rest != nil ? 2 : 1) : nil
        }
        // A number alone: the season comes from the folder, or is the first.
        let tail = rest ?? w
        guard let n = tail.lazy.compactMap({ $0.firstMatch(of: /^(?:e|ep|episode)?(\d{1,4})(?:v\d+)?$/)?.1 }).compactMap({ Int($0) }).first(where: { $0 != film.year }) else { return nil }
        if n == film.absolute { return 1 }
        let inFolder = folders.lazy.reversed().compactMap(season(in:)).first
        return n == episode && (inFolder ?? 1) == film.season ?? 1 ? 1 : nil
    }

    private static func numbers(_ name: String) -> (season: Int, first: Int, last: Int)? {
        let m = name.firstMatch(of: /(?i)(?:^|[^a-z0-9])s(?:eason)?[ ._-]*(\d{1,3})[ ._-]*e(?:p(?:isode)?)?[ ._-]*(\d{1,4})(?:[ ._-]*-?[ ._-]*e(\d{1,4}))?/)?.output
            ?? name.firstMatch(of: /(?i)(?:^|[^a-z0-9])(\d{1,2})x(\d{1,3})(?:-(\d{1,3}))?(?:[^a-z0-9]|$)/)?.output
        guard let m, let s = Int(m.1), let e = Int(m.2) else { return nil }
        return (s, e, m.3.flatMap { Int($0) } ?? e)
    }

    private static func season(in folder: String) -> Int? {
        if folder.contains(/(?i)(^|[^a-z])(specials?|ovas?)$/) { return 0 }
        return folder.firstMatch(of: /(?i)(?:^|[^a-z0-9])s(?:eason)?[ ._-]*(\d{1,3})(?:[^0-9]|$)/).flatMap { Int($0.1) }
    }

    private static let releaseWords: Set<String> = [
        "2160p", "1080p", "720p", "576p", "480p", "1080i", "4k", "uhd", "bluray", "blu", "bd", "bdrip", "brrip", "remux", "web", "webdl", "webrip",
        "hdtv", "dvd", "dvdrip", "proper", "repack", "x264", "x265", "h264", "h265", "hevc", "av1", "hdr", "hdr10", "extended", "remastered", "unrated",
    ]

    /// What follows a film's name in its own releases: its year, the rip, or nothing but tags.
    private static func isRelease(_ rest: [String], year: Int?) -> Bool {
        var rest = rest
        if let y = rest.first.flatMap(Int.init), (1880...2099).contains(y) {
            if let year, y != year { return false }
            rest.removeFirst()
        }
        return rest.first.map { releaseWords.contains($0) } ?? true || tagsOnly(rest)
    }

    private static let flags: Set<String> = ["forced", "sdh", "cc", "hi", "signs", "songs", "full", "default"]

    private static func tagsOnly(_ w: [String]) -> Bool { w.allSatisfy { flags.contains($0) || known($0) != nil || Int($0).map { $0 < 100 } ?? false } }

    private static func known(_ word: String) -> String? {
        guard word.count >= 2, word.allSatisfy(\.isLetter) else { return nil }
        let key = langKey(word)
        // `langKey` gives back what it doesn't know.
        return key != "und" && (key != word || (word.count == 2 && Locale(identifier: "en").localizedString(forLanguageCode: word).map { $0 != word } ?? false)) ? key : nil
    }

    /// The language a name ends in, before its flags: "Film.en.forced", "Film.pt-BR".
    static func lang(_ name: String) -> String? {
        if name.contains(/(?i)[ ._-]pt[-_]?br([ ._-]|$)/) { return "pt-BR" }
        var w = words(name)
        while let last = w.last, flags.contains(last), w.count > 1, last != "hi" || known(w[w.count - 2]) != nil { w.removeLast() }
        guard w.count > 1, let last = w.last else { return nil }
        return known(last)
    }

    private static func lang(folder: String) -> String? {
        let w = words(folder)
        return w.count == 1 ? known(w[0]) : nil
    }
}
