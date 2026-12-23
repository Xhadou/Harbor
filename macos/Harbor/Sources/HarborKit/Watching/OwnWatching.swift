import Foundation

// A profile that keeps its watching to itself (no Stremio login, or a login shared with another
// profile): what one playback writes into its vault, and how its marks read back. AppModel.kt
// `savePrivateProgress`, `refreshWatched` and `episodesWatched`; local-cw.ts, resume.ts and
// manual-watched.ts on the Mac write the same.

/// What one save of a playback writes, for `Vault.recordWatching` and `Vault.recordWatched`.
public struct OwnProgress: Hashable, Sendable {
    /// The Continue Watching entry (local-cw.ts LocalCwEntry).
    public var cw: JSON.Object
    /// "id|s1e2" for an episode, the title's id for a film (resume.ts).
    public var resumeKey: String
    public var resume: JSON.Object
    /// A film seen to its end leaves Continue Watching.
    public var finishedMovie: Bool
    /// Seen far enough that Continue Watching drops it here at once.
    public var done: Bool
    /// Seen far enough to count as watched (70%, or the profile's own point).
    public var watched: Bool
    /// An episode seen to its end has no place to go back to (use-resume-autosave.ts).
    public var over = false
    public var season: Int?
    public var episode: Int?

    /// `videoId` is the title id plus ":season:episode" (or ":episode" for anime ids); a film's is its own id.
    public static func make(
        id: String, type: String, name: String, poster: String?, videoId: String,
        offsetMs: Int, durationMs: Int, point: Double?, now: Int
    ) -> OwnProgress {
        let series = type != "movie"
        let rest = videoId.removePrefix(id).removePrefix(":").split(on: ":").compactMap { Int($0) }
        var season: Int?, episode: Int?
        if series {
            if rest.count >= 2 { season = rest[rest.count - 2]; episode = rest[rest.count - 1] }
            else if rest.count == 1 { season = 1; episode = rest[0] }
        }
        var cw: JSON.Object = ["id": .string(id), "type": .string(series ? "series" : "movie"), "name": .string(name)]
        if let poster { cw["poster"] = .string(poster) }
        cw["source"] = "library"
        if let season { cw["season"] = JSON(season) }
        if let episode { cw["episode"] = JSON(episode) }
        if series { cw["videoId"] = .string(videoId) }
        cw["positionMs"] = JSON(offsetMs)
        cw["durationMs"] = JSON(durationMs)
        cw["t"] = JSON(now)
        let resumeKey = if let season, let episode { "\(id)|s\(season)e\(episode)" } else { id }
        let finishedMovie = !series && positionFinished(timeOffset: offsetMs, duration: durationMs, point: point)
        let done = finishedMovie || (point != nil && positionFinished(timeOffset: offsetMs, duration: durationMs, point: point))
        let watched = countsAsWatched(offsetMs: offsetMs, durationMs: durationMs, point: point) && (!series || (season != nil && episode != nil))
        return OwnProgress(
            cw: cw, resumeKey: resumeKey, resume: ["ms": JSON(offsetMs), "t": JSON(now)], finishedMovie: finishedMovie,
            done: done, watched: watched, over: series && positionFinished(timeOffset: offsetMs, duration: durationMs, point: point), season: season, episode: episode)
    }

    /// The same playback as a Continue Watching item, to show at once while the vault write is on its way.
    public func item(now: Int) -> LibItem {
        let type = cw["type"]?.text ?? "movie"
        return LibItem(
            id: cw["id"]?.text ?? "", name: cw["name"]?.text ?? "", type: type, poster: cw["poster"]?.text, mtime: isoOf(now),
            state: LibState(timeOffset: cw["positionMs"]?.looseInt ?? 0, duration: cw["durationMs"]?.looseInt ?? 0,
                            videoId: cw["videoId"]?.text ?? cw["id"]?.text))
    }
}

/// Whether the profile's own marks already hold this; spares a vault write every minute of the credits.
public func alreadyMarked(_ marks: WatchedMarks, id: String, season: Int?, episode: Int?) -> Bool {
    if let season, let episode { return marks.episodes.contains("\(id)|\(season)|\(episode)") }
    return marks.movies.contains(id)
}

/// A film's watched state for a profile keeping its watching apart: its own mark, or where it was
/// left past the chosen point.
public func ownFilmWatched(ids: [String], marks: WatchedMarks, place: LibItem?, point: Double?) -> Bool {
    ids.contains { marks.movies.contains($0) } || pastPoint(place?.state, point: point)
}

/// A show's watched "season:episode" keys: the profile's own marks (an "unwatched" one wins), else
/// the cloud item's field, or a `place` left past the chosen point.
public func episodesWatched(ids: [String], cloud: LibItem?, videos: [Video], marks: WatchedMarks, place: LibItem?, point: Double?) -> Set<String> {
    let fromCloud = WatchedBits.decode(cloud?.state?.watched, videos) ?? []
    let past = place.flatMap { pastPoint($0.state, point: point) ? episodeOf($0, in: videos)?.key : nil }
    func mark(_ season: Int, _ episode: Int) -> Bool? {
        for id in ids {
            let k = "\(id)|\(season)|\(episode)"
            if marks.episodes.contains(k) { return true }
            if marks.unwatched.contains(k) { return fromCloud.contains("\(season):\(episode)") && (cloud?.mtimeMs ?? 0) > marks.unwatchedAt[k] ?? .max }
        }
        return nil
    }
    var out = Set<String>()
    for v in videos {
        let key = "\(v.season):\(v.episode)"
        if mark(v.season, v.episode) ?? (fromCloud.contains(key) || key == past) { out.insert(key) }
    }
    return out
}
