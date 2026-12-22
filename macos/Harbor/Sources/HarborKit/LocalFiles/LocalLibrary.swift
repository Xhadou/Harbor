import Foundation

/// A film with its versions, or a show with its episodes, as a card shows it.
public struct LocalGroup: Hashable, Sendable, Identifiable {
    public var id: String
    /// A film's versions, the best first; a show's files, episode after episode.
    public var files: [LocalFile]

    public var head: LocalFile { isShow ? files.first { $0.art != nil } ?? files[0] : files[0] }
    public var isShow: Bool { files[0].type == .show }
    public var addedAt: Int { files.map(\.addedAt).max() ?? 0 }
    /// The episodes, each with its versions.
    public var episodes: [[LocalFile]] {
        Dictionary(grouping: files, by: \.versionKey).values.map(LocalFile.best).sorted { $0[0].place < $1[0].place }
    }
}

extension LocalFile {
    /// Its picture: a file beside it before TMDB's.
    public var art: String? { localArt?.poster.map { $0.hasPrefix("/") ? URL(filePath: $0).absoluteString : $0 } ?? poster }
    var place: (Int, Int, String) { (season ?? 0, episode ?? 0, filename) }
}

/// The films and episodes on this Mac's disk, for everyone who uses it, and what was taken out
/// (local-library.ts, removals.ts). A scan never brings back what was taken out; adding its folder
/// again by hand does.
public struct LocalLibrary: Codable, Hashable, Sendable {
    public private(set) var files: [LocalFile] = []
    public private(set) var removed: Set<String> = []

    public init() {}

    /// What the current app kept of them.
    public init(files: [LocalFile], removed: Set<String>) {
        self.removed = removed
        self.files = files.filter { !removed.contains($0.path) }.sorted { $0.addedAt > $1.addedAt }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(files: try c.decode([LocalFile].self, forKey: .files).map(\.rightlyNumbered), removed: try c.decodeIfPresent(Set<String>.self, forKey: .removed) ?? [])
    }

    // MARK: Changing it

    /// How many were taken in. One that is there already is put in anew.
    @discardableResult
    public mutating func add(_ new: [LocalFile], restoring: Bool = false) -> Int {
        if restoring { removed.subtract(new.map(\.path)) }
        let taken = Dictionary(new.filter { !removed.contains($0.path) }.map { ($0.path, $0.rightlyNumbered) }) { $1 }
        guard !taken.isEmpty else { return 0 }
        let kept = files.filter { taken[$0.path] == nil }
        files = (kept + taken.values.sorted { $0.path < $1.path }).enumerated().sorted { ($0.element.addedAt, $1.offset) > ($1.element.addedAt, $0.offset) }.map(\.element)
        return taken.count
    }

    public mutating func remove(_ ids: Set<String>) {
        removed.formUnion(files.filter { ids.contains($0.id) }.map(\.path))
        files.removeAll { ids.contains($0.id) }
    }

    public mutating func removeFolder(_ folder: String) { remove(Set(files.filter { $0.folder == folder }.map(\.id))) }

    public mutating func change(_ ids: Set<String>, _ body: (inout LocalFile) -> Void) {
        for i in files.indices where ids.contains(files[i].id) { body(&files[i]) }
    }

    /// The title these files are of, picked by hand.
    public mutating func identify(_ ids: Set<String>, as m: TitleMatch, _ identity: ServerIdentity, movie: Bool) {
        change(ids) {
            $0.tmdbId = identity.tmdbId; $0.imdbId = identity.imdbId
            $0.title = m.name; $0.year = m.year ?? $0.year; $0.type = movie ? .movie : .show
            $0.poster = m.poster ?? $0.poster; $0.needsReview = nil
        }
    }

    // MARK: Reading it

    public struct Folder: Hashable, Sendable, Identifiable {
        public var path: String
        public var count: Int
        public var id: String { path }
        public var name: String { (path as NSString).lastPathComponent }
    }

    /// A folder is known by the files that came from it.
    public var folders: [Folder] {
        Dictionary(files.compactMap { $0.folder }.map { ($0, 1) }, uniquingKeysWith: +).map { Folder(path: $0.key, count: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func files(_ ids: Set<String>) -> [LocalFile] { files.filter { ids.contains($0.id) } }

    /// The files of a film or an episode, the best first. An episode counts when the file holds it
    /// among others.
    public func files(of i: ServerIdentity, _ kind: ServerTitle.Kind) -> [LocalFile] {
        LocalFile.best(files.filter { f in
            guard f.kind == kind, f.identity.title.matches(i.title) else { return false }
            guard kind == .series else { return true }
            guard let span = f.span, let season = i.season, let episode = i.episode else { return false }
            return span.season == season && (span.episode...max(span.episodeEnd, span.episode)).contains(episode)
        })
    }

    public func file(titleId: String) -> LocalFile? { files.first { "local:\($0.id)" == titleId } }

    /// The file and its other versions.
    public func versions(of f: LocalFile) -> [LocalFile] { LocalFile.best(files.filter { $0.versionKey == f.versionKey }) }

    /// Every episode of the show that is here.
    public func episodes(of i: ServerIdentity) -> [LocalFile] {
        files.filter { $0.type == .show && $0.identity.title.matches(i.title) }.sorted { $0.place < $1.place }
    }

    /// The episode after this file that is on the disk too.
    public func after(_ f: LocalFile) -> LocalFile? {
        guard f.type == .show, let at = f.span else { return nil }
        let key = Self.show(f)
        let later = files.filter { $0.type == .show && Self.show($0) == key }.sorted { $0.place < $1.place }
        return later.first { ($0.season ?? 0, $0.episode ?? 0) > (at.season, at.episodeEnd) }.map { versions(of: $0)[0] }
    }

    /// Episodes belong together by their show's id, or by its name.
    static func show(_ f: LocalFile) -> String { (f.imdbId ?? (f.title.isEmpty ? f.filename : f.title)).lowercased() }

    public var groups: [LocalGroup] {
        var order: [String] = [], by: [String: [LocalFile]] = [:]
        for f in files {
            let key = f.type == .show ? "show:" + Self.show(f) : f.titleKey
            if by[key] == nil { order.append(key) }
            by[key, default: []].append(f)
        }
        return order.map { key in
            let of = by[key]!
            return LocalGroup(id: key, files: of[0].type == .show ? of.sorted { $0.place < $1.place } : LocalFile.best(of))
        }
    }
}

// MARK: The page's order and filters

extension ServerShelf {
    /// Any of the genres will do here, and what isn't known comes last whichever way it is sorted.
    public func shown(_ groups: [LocalGroup], in kind: Kind? = nil) -> [LocalGroup] {
        let kind = kind ?? self.kind, needle = text.trimmingCharacters(in: .whitespaces)
        let some = groups.filter { g in
            if kind == .movie || kind == .series, g.isShow != (kind == .series) { return false }
            return (genres.isEmpty || g.files.contains { !genres.isDisjoint(with: $0.genres ?? []) })
                && (needle.isEmpty || g.files.contains { $0.title.localizedCaseInsensitiveContains(needle) })
        }
        func by(_ value: (LocalGroup) -> Double?) -> [LocalGroup] {
            some.enumerated().map { (at: $0.offset, group: $0.element, value: value($0.element)) }.sorted { a, b in
                guard let x = a.value, let y = b.value else { return a.value == nil && b.value == nil ? a.at < b.at : a.value != nil }
                return x == y ? a.at < b.at : descending == (x > y)
            }.map(\.group)
        }
        switch sort {
        case .title: return some.sorted { $0.head.title.localizedStandardCompare($1.head.title) == (descending ? .orderedDescending : .orderedAscending) }
        case .added: return by { Double($0.addedAt) }
        case .year: return by { $0.head.year.map(Double.init) }
        case .rating: return by { $0.head.rating }
        // How long an episode is says little about a show: films come after them all.
        case .runtime: return some.filter(\.isShow) + by { $0.isShow ? nil : $0.head.runtime }.filter { !$0.isShow }
        }
    }

    /// The genres there are, the most frequent first.
    public static func genres(_ groups: [LocalGroup]) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for g in groups { for name in Set(g.files.flatMap { $0.genres ?? [] }) { counts[name, default: 0] += 1 } }
        let sorted = counts.sorted { a, b in a.value == b.value ? a.key < b.key : a.value > b.value }
        return sorted.map { ($0.key, $0.value) }
    }
}

// MARK: Keeping it

/// The library's file on this Mac. One that can't be read is set aside, never written over.
public actor LocalLibraryStore {
    private let file: URL

    public init(file: URL) { self.file = file }

    public func load() -> LocalLibrary? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        if let l = try? JSONDecoder().decode(LocalLibrary.self, from: data) { return l }
        let aside = file.appendingPathExtension("unreadable")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: file, to: aside)
        return nil
    }

    public func save(_ l: LocalLibrary) throws { try Self.write(l, to: file) }

    static func write(_ l: LocalLibrary, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(l).write(to: file, options: .atomic)
    }
}
