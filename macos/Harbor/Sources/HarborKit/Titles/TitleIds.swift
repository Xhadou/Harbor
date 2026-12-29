// One title goes by several ids: a row may open it by its TMDB id while the library keeps it by
// its IMDb one. These find it by any of them, so a title left part-way resumes from wherever it
// was opened.

/// The ways the apps write these ids.
public func idForms(_ of: [String]) -> [String] {
    var seen = Set<String>()
    var out: [String] = []
    for id in of {
        let clean = ["series:", "movie:", "tmdb:"].first(where: id.startsWith).map(id.removePrefix) ?? id
        for form in [id, clean, "tmdb:\(clean)", "series:\(clean)", "movie:\(clean)"] where seen.insert(form).inserted { out.append(form) }
    }
    return out
}

/// The library's item for a title. The one kept by the id the title was opened by wins when it
/// holds a place; then the latest place kept under another of its ids. A film and a series may
/// share a TMDB number, so the kind has to agree.
public func findItem(_ items: [LibItem], type: String, ids: [String]) -> LibItem? {
    let forms = Set(idForms(ids))
    let mine = items.filter { forms.contains($0.id) && ($0.type == "movie") == (type == "movie") }
    let own = mine.first { $0.id == ids.first }
    let placed = mine.filter { ($0.state?.timeOffset ?? 0) > 0 }
    if let own, placed.contains(own) { return own }
    var latest: LibItem?
    for p in placed where latest == nil || p.mtimeMs > latest!.mtimeMs { latest = p }
    return latest ?? own ?? mine.first
}

/// An anime entry numbers its own episodes, so another catalog's season and episode say nothing about it.
private func sharesNumbers(_ id: String) -> Bool { id.startsWith("tt") || id.startsWith("tmdb:") }

/// Whether the place an item holds is in this video: a film has one, an episode goes by its id or its number.
public func holdsPlaceIn(_ item: LibItem, title: String, videoId: String) -> Bool {
    if item.type == "movie" { return true }
    guard let saved = item.state?.videoId else { return false }
    if saved == videoId { return true }
    if !sharesNumbers(item.id) || !sharesNumbers(title) { return false }
    guard let at = seasonEpisode(item.id, saved), let there = episodeNumbers(videoId) else { return false }
    return at == there
}

/// The episode an item's saved place is in, of a show's list.
public func episodeOf(_ item: LibItem, in videos: [Video]) -> Video? {
    videos.first { $0.id == item.state?.videoId } ?? videos.first { holdsPlaceIn(item, title: $0.id, videoId: $0.id) }
}

/// Season and episode off the end of a video id, whichever id of the title it starts with.
private func episodeNumbers(_ videoId: String) -> SeasonEpisode? {
    let parts = videoId.split(on: ":")
    guard parts.count >= 3, let s = Int32(parts[parts.count - 2]), let e = Int32(parts[parts.count - 1]) else { return nil }
    return SeasonEpisode(season: Int(s), episode: Int(e))
}

public struct SeasonEpisode: Hashable, Codable, Sendable {
    public var season: Int
    public var episode: Int

    public init(season: Int, episode: Int) { self.season = season; self.episode = episode }

    public var key: String { "\(season):\(episode)" }
}

/// "S2 · E8" from a video id ("tt…:2:8"; "kitsu:42:8" is season 1).
public func seasonEpisode(_ id: String, _ videoId: String?) -> SeasonEpisode? {
    guard let videoId else { return nil }
    let rest = videoId.removePrefix(id).removePrefix(":").split(on: ":").compactMap { Int32($0).map(Int.init) }
    switch rest.count {
    case 2...: return SeasonEpisode(season: rest[rest.count - 2], episode: rest[rest.count - 1])
    case 1: return SeasonEpisode(season: 1, episode: rest[0])
    default: return nil
    }
}

/// The id a title is played, and its place kept, under. A TMDB id gives way to the IMDb one once
/// that is known: kept under both, one title would be two in Continue Watching.
public func playId(opened: String, imdb: String?) -> String {
    if opened.startsWith("tmdb:"), let imdb, imdb.startsWith("tt") { return imdb.substringBefore(":") }
    return opened
}
