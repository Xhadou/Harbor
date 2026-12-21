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
