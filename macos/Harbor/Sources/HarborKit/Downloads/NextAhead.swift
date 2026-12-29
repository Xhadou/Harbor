import Foundation

/// What names a release across a show's episodes, so the next one can be had from the same (pre-download-source.ts).
public struct ReleaseMark: Codable, Hashable, Sendable {
    public var infoHash: String?
    public var addonId: String?
    public var resolution: String?
    public var releaseGroup: String?
    public var audioLanguages: [String]?
    public var bingeGroup: String?

    public init(infoHash: String? = nil, addonId: String? = nil, resolution: String? = nil, releaseGroup: String? = nil, audioLanguages: [String]? = nil, bingeGroup: String? = nil) {
        self.infoHash = infoHash; self.addonId = addonId; self.resolution = resolution
        self.releaseGroup = releaseGroup; self.audioLanguages = audioLanguages; self.bingeGroup = bingeGroup
    }

    public init(_ s: ParsedStream) {
        self.init(infoHash: s.stream.infoHash, addonId: s.stream.addonId, resolution: s.resolution.rawValue, releaseGroup: s.releaseGroupNormalized,
                  audioLanguages: s.audioLanguages, bingeGroup: s.stream.behaviorHints?.bingeGroup)
    }

    public init(_ s: PlayedSource) {
        self.init(infoHash: s.infoHash, addonId: s.addonId, resolution: s.resolution, releaseGroup: s.releaseGroup, audioLanguages: s.languages, bingeGroup: s.bingeGroup)
    }

    /// It names a release, not just an addon.
    public var names: Bool { [infoHash, bingeGroup, releaseGroup].contains { $0?.isEmpty == false } }

    func matches(_ s: ParsedStream) -> Bool {
        if let resolution, resolution != s.resolution.rawValue { return false }
        let mine = spoken(audioLanguages), theirs = spoken(s.audioLanguages)
        if !mine.isEmpty, !theirs.isEmpty, mine.isDisjoint(with: theirs) { return false }
        if let infoHash, infoHash.lowercased() == s.stream.infoHash?.lowercased() { return true }
        if let bingeGroup, bingeGroup == s.stream.behaviorHints?.bingeGroup { return true }
        return releaseGroup != nil && releaseGroup == s.releaseGroupNormalized
    }

    private func spoken(_ l: [String]?) -> Set<String> { Set(l ?? []).subtracting(["Multi"]) }

    private func score(_ s: ParsedStream) -> Int {
        (addonId != nil && (s.stream.addonId == addonId || s.stream.contributors?.contains { $0.id == addonId } == true) ? 4 : 0)
            + (releaseGroup != nil && s.releaseGroupNormalized == releaseGroup ? 2 : 0)
            + (spoken(audioLanguages).isDisjoint(with: s.audioLanguages) ? 0 : 2)
            + (resolution == s.resolution.rawValue ? 1 : 0)
    }

    /// The episode's source of this release; the best there is where no release is known.
    public static func pick(_ ranked: [ScoredStream], like mark: ReleaseMark?, season: Int, episode: Int) -> ScoredStream? {
        let fit = ranked.filter { r in
            let s = r.parsed, url = s.stream.url ?? ""
            if s.stream.opensPage || (url.isEmpty || url == "#") && TorrentSource(s.stream) == nil { return false }
            guard let e = s.episode else { return true }
            guard let n = s.season else { return e == episode }
            return n == season && (e...max(e, s.episodeEnd ?? e)).contains(episode)
        }
        guard let mark, mark.names else { return fit.first }
        return fit.filter { mark.matches($0.parsed) }.stableSorted { mark.score($0.parsed) > mark.score($1.parsed) }.first
    }
}

/// How the next episode's download stands while this one plays (pre-download-next.tsx).
public enum AheadStep: Equatable, Sendable {
    case idle, finding, preparing, queued
    /// Stopped by hand: it stays so until the switch is turned off and on again.
    case stopped
    case failed(String)

    public static func isStopped(_ d: DownloadItem?, since enabledAt: Double) -> Bool { d?.status == .canceled && Double(d?.canceledAt ?? 0) >= enabledAt }
}
