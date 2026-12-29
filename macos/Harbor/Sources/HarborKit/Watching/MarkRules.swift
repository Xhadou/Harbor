import Foundation

// Whose watched marks are whose, and what was changed about them elsewhere (stremio-watched-pull.ts,
// private-sections.ts).

/// The profile holding the primary's Stremio login. Its marks are Stremio's alone: the vault's are
/// neither sent nor read for it.
public func primaryLoginHolder(_ profiles: [Profile]) -> String? {
    profiles.first(where: \.isPrimary).map { loginHolder(profiles, $0.syncId) }
}

/// How much newer Stremio's record has to be than the mark. The place a playback writes just after it is newer too
/// and doesn't always say the film was seen.
public let unmarkGraceMs = 5 * 60_000

/// Films with a mark in the vault that Stremio says were not seen, and says so since: unmarked in another app.
public func unmarkedElsewhere(_ library: [LibItem], marks: [WatchedMark]) -> [String] {
    let films = Dictionary(marks.filter { $0.episode == nil }.map { ($0.id, $0.at) }) { max($0, $1) }
    guard !films.isEmpty else { return [] }
    return library.compactMap { i in
        guard i.type == "movie", !i.removed || i.temp, !animeId(i.id), let s = i.state, s.flaggedWatched == 0, s.timesWatched == 0,
              let at = idForms([i.id]).compactMap({ films[$0] }).max(), i.mtimeMs > at + unmarkGraceMs else { return nil }
        return i.id
    }
}

/// The films a login's profile has seen: Stremio's, and the vault's own that weren't unmarked since.
public func filmsWatched(_ library: [LibItem], marks: WatchedMarks, unmarked: [String]) -> Set<String> {
    let gone = Set(idForms(unmarked))
    return Set(library.filter { ($0.state?.flaggedWatched ?? 0) > 0 || ($0.state?.timesWatched ?? 0) > 0 }.map(\.id)).union(marks.movies.subtracting(gone))
}

/// How much of an episode was seen, for the bar under its picture (episode-progress.ts): the newest place under
/// any of the title's ids, where the episode is by the page's count or where it aired.
public func episodeShare(_ places: KeptPlaces, ids: [String], at: SeasonEpisode, aired: SeasonEpisode?, runtimeMin: Int?, watched: Bool) -> Double {
    if watched { return 1 }
    let found = [at, aired].compactMap { $0 }.compactMap { places.place(ids, $0) }.max { $0.t < $1.t }
    return found?.part(runtimeMin: runtimeMin) ?? 0
}
