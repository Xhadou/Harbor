/// Where a show's page opens: the episode, and whether it is one to carry on with rather than start.
public struct Opening: Hashable, Sendable {
    public var episode: Video
    public var resume: Bool
}

/// Out by now; an episode without a date counts as out.
private func isOut(_ v: Video, now: Int) -> Bool {
    guard let r = v.released else { return true }
    var at = isoMs(r)
    if at <= 0 { at = ISODate.dateMs(r.take(10)) ?? 0 }
    return at <= now
}

/// The episode a show's page opens on, of its `episodes` in order: the one `asked` for (a card or a
/// link) or `pointed` at (a day in the history or the calendar), then the one left part-way (`place`, the profile's saved place while it is in progress),
/// then the first unwatched one from the one `last` played on, then the first unwatched one there
/// is. Episodes not out yet are passed over; caught up, it stays on the last one played.
public func openingEpisode(
    _ episodes: [Video], watched: Set<String>, asked: String?, pointed: SeasonEpisode? = nil, place: LibItem?, last: LibItem?, now: Int
) -> Opening? {
    guard !episodes.isEmpty else { return nil }
    let partWay = place.flatMap { episodeOf($0, in: episodes) }
    // Gone to by its number: that one, seen or not.
    if let pointed, let v = episodes.first(where: { $0.season == pointed.season && $0.episode == pointed.episode }) { return Opening(episode: v, resume: v == partWay) }
    let wanted = episodes.first { $0.id == asked }
    if let wanted, wanted == partWay || !watched.contains(wanted.key) { return Opening(episode: wanted, resume: wanted == partWay) }
    if let partWay { return Opening(episode: partWay, resume: true) }
    let lastOne = last.flatMap { episodeOf($0, in: episodes) }
    // An anime id has no ticks in the cloud: its item says only that the last episode was seen.
    var seen = watched
    if let lastOne, let last, (last.state?.flaggedWatched ?? 0) > 0, !last.id.startsWith("tt") { seen.insert(lastOne.key) }
    func fresh(_ list: ArraySlice<Video>) -> Video? { list.first { !seen.contains($0.key) && isOut($0, now: now) } }
    let from = lastOne.flatMap { episodes.firstIndex(of: $0) } ?? 0
    let next = fresh(episodes[from...]) ?? fresh(episodes[...]) ?? lastOne ?? episodes[0]
    return Opening(episode: next, resume: false)
}

/// Where a season's row starts: the episode the page opens on when it is in it, else its first unwatched one.
public func landingIn(_ season: [Video], start: Video?, watched: Set<String>, now: Int) -> Int {
    if let i = season.firstIndex(where: { $0.id == start?.id }) { return i }
    return max(0, season.firstIndex { !watched.contains($0.key) && isOut($0, now: now) } ?? -1)
}
