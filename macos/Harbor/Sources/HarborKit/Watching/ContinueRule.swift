/// Stremio's own marks, as the Mac keeps them (CW_FINISHED_RATIO, CW_WATCHED_RATIO in stremio.ts).
public let cwFinishedRatio = 0.9
public let cwWatchedRatio = 0.7

/// Past this share of its length a title is finished, wherever the app decides it (the rows, the vault, the save): the profile's watched `point` once it chose one.
public func positionFinished(timeOffset: Int, duration: Int, point: Double? = nil) -> Bool {
    duration > 0 && Double(timeOffset) / Double(duration) >= (point ?? cwFinishedRatio)
}

/// Whether a film is done with, so its saved place is no reason to keep it in Continue Watching
/// (the Mac's movieDoneWith). Past 90% it is finished. Playback flags a film only past 70%, so
/// a flagged film short of that was marked watched by hand and is done too; one marked watched
/// between 70% and 90% stays, as the player itself counts 70% as watched.
public func movieDoneWith(timeOffset: Int, duration: Int, flaggedWatched: Bool, point: Double? = nil) -> Bool {
    if positionFinished(timeOffset: timeOffset, duration: duration, point: point) { return true }
    let ratio = duration > 0 ? Double(timeOffset) / Double(duration) : 0
    return flaggedWatched && ratio < cwWatchedRatio
}

/// An episode card of the profile's own Continue Watching stays until this share of its length (a little past the 90% a title is finished).
public let cwEpisodeDoneRatio = 0.92

/// Whether a saved episode place is past the point its card leaves the profile's own Continue Watching.
public func episodeDoneWith(timeOffset: Int, duration: Int, point: Double? = nil) -> Bool {
    duration > 0 && Double(timeOffset) / Double(duration) >= (point ?? cwEpisodeDoneRatio)
}

extension LibItem {
    /// A show whose last played episode was seen to its end not long ago: Stremio keeps no place for
    /// it, but Continue Watching goes on with the next one (cw-resurface.ts, 45 days). One taken off
    /// the row part-way says how far it had got and stays off.
    public func finishedLately(now: Int, point: Double? = nil) -> Bool {
        guard type != "movie", !removed || temp, let s = state, s.timeOffset <= 0, s.flaggedWatched > 0, s.videoId?.isEmpty == false,
              positionFinished(timeOffset: s.reached, duration: s.duration, point: point) else { return false }
        let played = s.lastWatched.map(isoMs) ?? 0
        return now - (played > 0 ? played : mtimeMs) < 45 * 86_400_000
    }
}

/// One of each title, where one was saved under more than one of its ids: the place saved last counts (dedupeAnimeCw).
/// `places` is all that is saved, finished ones too, so an older place doesn't come back once its title was seen to the end.
public func oneOfEach(_ items: [LibItem], among places: [LibItem], name: (String) -> String) -> [LibItem] {
    func key(_ i: LibItem) -> String { (i.type == "movie" ? "movie|" : "show|") + name(i.id) }
    var latest: [String: Int] = [:], seen = Set<String>()
    for p in places where (p.state?.timeOffset ?? 0) > 0 { latest[key(p)] = max(latest[key(p)] ?? 0, p.mtimeMs) }
    return items.filter { $0.mtimeMs >= latest[key($0)] ?? 0 && seen.insert(key($0)).inserted }
}
