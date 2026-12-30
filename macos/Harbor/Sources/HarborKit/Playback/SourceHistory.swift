import CryptoKit
import Foundation

/// What a source is known by when it is looked for again (playback-history.ts): its torrent, addon, release and
/// quality. Its link is kept as a digest only, as it can hold an addon's key.
public struct PlayedSource: Hashable, Sendable {
    public var infoHash: String?
    public var fileIdx: Double?
    public var addonId: String?
    public var link: String?
    public var parsedTitle: String?
    public var resolution: String?
    public var releaseGroup: String?
    public var source: String?
    public var languages: [String] = []
    public var size: Double?
    public var bingeGroup: String?
    public var savedAt = 0

    public init() {}

    public init(_ p: ParsedStream) {
        let s = p.stream
        infoHash = s.infoHash
        fileIdx = s.fileIdx
        addonId = s.addonId.isEmpty ? nil : Self.identity(s.addonId)
        link = s.url.flatMap(Self.digest)
        parsedTitle = p.parsedTitle.nilIfEmpty
        resolution = p.resolution.rawValue
        releaseGroup = p.releaseGroupNormalized
        source = p.source.rawValue
        languages = p.audioLanguages
        size = p.size
        bingeGroup = s.behaviorHints?.bingeGroup
    }

    /// Reads the released app's own entries as well, whose names these are.
    init?(_ json: JSON) {
        guard let o = json.object, let at = o["savedAt"]?.looseInt else { return nil }
        infoHash = o["infoHash"]?.string
        fileIdx = o["fileIdx"]?.double
        addonId = o["addonId"]?.string.map(Self.identity)
        link = o["urlFingerprint"]?.string ?? o["url"]?.string.flatMap(Self.digest)
        parsedTitle = o["parsedTitle"]?.string
        resolution = o["resolution"]?.string
        releaseGroup = o["releaseGroup"]?.string
        source = o["source"]?.string
        languages = (o["audioLanguages"]?.array ?? []).compactMap(\.string)
        size = o["size"]?.double
        bingeGroup = o["bingeGroup"]?.string
        savedAt = at
    }

    var json: JSON {
        var o: JSON.Object = ["savedAt": JSON(savedAt)]
        for (key, value) in [("infoHash", infoHash), ("addonId", addonId), ("urlFingerprint", link), ("parsedTitle", parsedTitle), ("resolution", resolution),
                             ("releaseGroup", releaseGroup), ("source", source), ("bingeGroup", bingeGroup)] {
            if let value { o[key] = .string(value) }
        }
        if let fileIdx { o["fileIdx"] = JSON(fileIdx) }
        if let size { o["size"] = JSON(size) }
        if !languages.isEmpty { o["audioLanguages"] = .array(languages.map(JSON.string)) }
        return .object(o)
    }

    /// A path or a link alone can't tell the same release in the next episode.
    var isOnline: Bool { [infoHash, addonId, bingeGroup, releaseGroup].contains { $0?.isEmpty == false } }

    static func digest(_ url: String) -> String? {
        guard !url.isEmpty, !url.hasPrefix("/"), !url.lowercased().hasPrefix("file:") else { return nil }
        return SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func identity(_ id: String) -> String {
        id.contains("//") && !id.hasPrefix("harbor-plugin://") ? "playback-private:" + (digest(id) ?? "") : id
    }

    // MARK: Is it this one

    func isOffered(by s: AddonStream) -> Bool {
        guard let addonId, !addonId.isEmpty else { return false }
        return Self.identity(s.addonId) == addonId || s.contributors?.contains { Self.identity($0.id) == addonId } == true
    }

    private func sameTorrent(_ s: ParsedStream) -> Bool? {
        guard let mine = infoHash, let theirs = s.stream.infoHash, !mine.isEmpty, !theirs.isEmpty else { return nil }
        return mine.lowercased() == theirs.lowercased()
    }

    private var hasGroup: Bool { releaseGroup?.isEmpty == false }
    private var hasBinge: Bool { bingeGroup?.isEmpty == false }

    /// The very same file.
    public func isFile(_ s: ParsedStream) -> Bool {
        if let same = sameTorrent(s) { return same && (fileIdx == nil || s.stream.fileIdx == nil || fileIdx == s.stream.fileIdx) }
        if isOffered(by: s.stream), let parsedTitle, !parsedTitle.isEmpty, s.parsedTitle == parsedTitle, resolution == s.resolution.rawValue, source == s.source.rawValue,
           fileIdx == nil || s.stream.fileIdx == nil || fileIdx == s.stream.fileIdx, size == nil || s.size == nil || size == s.size { return true }
        guard let link, let url = s.stream.url, !url.isEmpty else { return false }
        return Self.digest(url) == link
    }

    /// The same torrent or binge group, else the same quality of the same kind from the same addon.
    func isSource(_ s: ParsedStream) -> Bool {
        if let same = sameTorrent(s) { return same }
        if hasBinge, let theirs = s.stream.behaviorHints?.bingeGroup, !theirs.isEmpty { return theirs == bingeGroup }
        return isOffered(by: s.stream) && resolution == s.resolution.rawValue && source == s.source.rawValue
    }

    /// Both name a language, and share none.
    private func otherDub(_ s: ParsedStream) -> Bool {
        let mine = languages.filter { $0 != "Multi" }, theirs = s.audioLanguages.filter { $0 != "Multi" }
        return !mine.isEmpty && !theirs.isEmpty && !mine.contains(where: theirs.contains)
    }

    private func otherQuality(_ s: ParsedStream) -> Bool { resolution?.isEmpty == false && resolution != s.resolution.rawValue }

    /// Surely the release of the last episode: not only its addon and quality.
    public func isRelease(_ s: ParsedStream) -> Bool {
        if otherQuality(s) || otherDub(s) { return false }
        if sameTorrent(s) == true { return true }
        if hasBinge, s.stream.behaviorHints?.bingeGroup == bingeGroup { return true }
        return hasGroup && s.releaseGroupNormalized == releaseGroup
    }

    /// The release, else what the same addon has of its quality and dub.
    func isLikeIt(_ s: ParsedStream) -> Bool {
        if isRelease(s) { return true }
        if !isOffered(by: s.stream) || otherDub(s) || otherQuality(s) { return false }
        if hasGroup, let theirs = s.releaseGroupNormalized, !theirs.isEmpty { return theirs == releaseGroup }
        return source?.isEmpty != false || source == s.source.rawValue
    }

    /// Of those that fit the one of its addon, then of its group and dub, then of its quality.
    public func nearest(_ list: [ScoredStream], _ fits: (ParsedStream) -> Bool) -> ScoredStream? {
        let mine = languages.filter { $0 != "Multi" }
        func score(_ s: ParsedStream) -> Int {
            (isOffered(by: s.stream) ? 4 : 0) + (hasGroup && s.releaseGroupNormalized == releaseGroup ? 2 : 0)
                + (mine.contains(where: s.audioLanguages.contains) ? 2 : 0) + (resolution == s.resolution.rawValue ? 1 : 0)
        }
        var best: (ScoredStream, Int)?
        for s in list where fits(s.parsed) {
            let n = score(s.parsed)
            if best.map({ n > $0.1 }) ?? true { best = (s, n) }
        }
        return best?.0
    }

    /// The very file where it is still offered, by its own addon before others that repeat it; else its release.
    public func remembered(in list: [ScoredStream]) -> ScoredStream? {
        let served = list.filter { isOffered(by: $0.parsed.stream) }
        return served.first { isFile($0.parsed) } ?? nearest(served, isRelease) ?? list.first { isFile($0.parsed) } ?? nearest(list, isRelease)
    }
}

/// The sources videos were last played from, on this Mac: each profile's by episode and by title for 30 days, and
/// for the whole Mac the one a season is watched from, for 120 (playback-history.ts, season-lock.ts).
public struct SourceHistory: Sendable {
    public static let day = 24 * 60 * 60 * 1000
    static let seasons = "sources.seasons"
    static func played(_ profile: String) -> String { "sources.played.\(profile)" }
    static func series(_ profile: String) -> String { "sources.series.\(profile)" }

    private let store: any Store
    private let now: @Sendable () -> Int

    public init(_ store: any Store, now: @escaping @Sendable () -> Int = nowMs) { self.store = store; self.now = now }

    /// An anime listing counts its episodes itself, so its source stands for all of it.
    public static func isAnimeListing(_ id: String) -> Bool { ["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: id.hasPrefix) }

    private static func key(_ title: String, _ season: Int?, _ episode: Int?) -> String {
        guard let season, let episode else { return title }
        return "\(title)|s\(season)e\(episode)"
    }

    private func read(_ key: String, days: Int) -> JSON.Object {
        let now = now()
        let all = store.string(key).flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object()
        return JSON.Object(all.filter { e in e.value["savedAt"]?.looseInt.map { now - $0 <= days * Self.day } ?? false }.map { ($0.key, $0.value) })
    }

    private func put(_ source: PlayedSource, at name: String, in key: String, days: Int, most: Int) {
        var source = source
        source.savedAt = now()
        var all = read(key, days: days)
        all[name] = source.json
        store.set(JSON.object(Self.newest(all, most)).serialized, for: key)
    }

    static func newest(_ all: JSON.Object, _ most: Int) -> JSON.Object {
        guard all.count > most else { return all }
        return JSON.Object(all.map { ($0.key, $0.value) }.sorted { $0.1["savedAt"]?.looseInt ?? 0 > $1.1["savedAt"]?.looseInt ?? 0 }.prefix(most).map { $0 })
    }

    /// `locks`: the profile keeps a season to its source. `standsIn`: its addon was only late, and is asked for the
    /// next episode as before.
    public func note(_ source: PlayedSource, profile: String, title: String, season: Int?, episode: Int?, locks: Bool, standsIn: Bool = false) {
        guard !title.isEmpty, !["local:", "iptv:"].contains(where: title.hasPrefix), source.isOnline || source.link != nil else { return }
        put(source, at: Self.key(title, season, episode), in: Self.played(profile), days: 30, most: 200)
        if standsIn { return }
        if source.isOnline { put(source, at: title, in: Self.series(profile), days: 30, most: 200) }
        if locks, episode != nil {
            let own = Self.isAnimeListing(title) ? nil : season
            put(source, at: own.map { "\(title)|s\($0)" } ?? "\(title)|all", in: Self.seasons, days: 120, most: 300)
        }
    }

    /// What this very video was played from.
    public func played(profile: String, title: String, season: Int?, episode: Int?) -> PlayedSource? {
        read(Self.played(profile), days: 30)[Self.key(title, season, episode)].flatMap(PlayedSource.init)
    }

    /// What the title was last played from, whichever episode.
    public func last(profile: String, title: String) -> PlayedSource? {
        if let kept = read(Self.series(profile), days: 30)[title].flatMap(PlayedSource.init), kept.isOnline { return kept }
        return read(Self.played(profile), days: 30).filter { $0.key == title || $0.key.hasPrefix(title + "|") }
            .compactMap { PlayedSource($0.value) }.filter(\.isOnline).max { $0.savedAt < $1.savedAt }
    }

    /// What the season is watched from, where a season keeps to its source.
    public func season(title: String, _ season: Int?) -> PlayedSource? {
        let all = read(Self.seasons, days: 120)
        let own = Self.isAnimeListing(title) ? nil : season
        return (own.flatMap { all["\(title)|s\($0)"] } ?? all["\(title)|all"]).flatMap(PlayedSource.init)
    }

    /// It turned out a placeholder: the video isn't tried with it again.
    public func drop(_ s: ParsedStream, profile: String, title: String, season: Int?, episode: Int?) {
        guard played(profile: profile, title: title, season: season, episode: episode)?.isFile(s) == true else { return }
        var all = read(Self.played(profile), days: 30)
        all[Self.key(title, season, episode)] = nil
        store.set(JSON.object(all).serialized, for: Self.played(profile))
    }

    /// The profile was deleted. What seasons are watched from is the Mac's, as in the released app.
    public func forget(_ profile: String) {
        store.remove(Self.played(profile))
        store.remove(Self.series(profile))
    }
}
