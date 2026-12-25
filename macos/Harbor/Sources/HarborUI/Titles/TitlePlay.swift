import HarborKit
import SwiftUI

// What Play on a title's page does and says, and the scores beside it: one rule for the Mac and the phone.

extension TitleModel {
    /// Not out yet, as far as anyone says.
    func isUpcoming(today: String) -> Bool {
        guard meta != nil else { return false }
        return extras?.dates?.isUpcoming(today: today) ?? ReleaseDates.isUpcoming(year: meta?.releaseInfo ?? ref.releaseInfo, today: today)
    }

    /// The scores the profile shows on title pages, of those there are.
    func scores(kid: Bool, settings: JSON.Object?) -> [TitleScore] {
        guard !kid else { return [] }
        let id = meta?.id ?? ref.id, r = ratings
        let head = headScores(id: id, listed: meta?.imdbRating ?? (id.hasPrefix("tt") && ref.id.hasPrefix("tt") ? ref.imdbRating : nil), anime: animeScores, omdbImdb: r?.imdb, rt: r?.rtCritics)
        return TitleScore.line(head: head, ratings: r, tmdb: extras?.facts?.vote, imdb: meta?.imdbId ?? id, movie: ref.isMovie, anime: isAnime, settings: settings)
    }

    var playLabel: String { Self.playLabel(ref.isMovie ? nil : opening?.episode, begun: begun) }

    /// Play carries on from where it was left.
    var begun: Bool { (ref.isMovie ? ref.id : opening?.episode.id).flatMap(resumeMs) != nil }

    /// `episode`: the show's that is played; none for a film, and where nobody listed any.
    static func playLabel(_ episode: Video?, begun: Bool) -> String {
        guard let e = episode else { return begun ? tr("Resume") : tr("Play") }
        let at: Words.Vars = ["s": e.season, "e": e.episode]
        return begun ? tr("Resume S{s}:E{e}", at) : tr("Play S{s}:E{e}", at)
    }

    /// What Play starts.
    var main: SourcesRequest? {
        if ref.isMovie { return SourcesRequest(title: ref, videoId: meta?.id ?? ref.id, startMs: resumeMs(ref.id)) }
        if let o = opening { return request(o.episode) }
        // Not out yet, and no episode listed: its first one, should it be early.
        return meta.map { m in m.videos.first.map(request) ?? SourcesRequest(title: ref, videoId: "\(m.id):1:1") }
    }

    func request(_ v: Video) -> SourcesRequest { SourcesRequest(title: ref, videoId: v.id, episode: v, startMs: resumeMs(v.id)) }

    /// The others of its series: the page's own film is left out.
    var seriesFilms: [TitleRef] { series?.parts.filter { !own($0) }.map(TitleRef.init) ?? [] }
    private func own(_ m: Meta) -> Bool {
        let ids = Set([asked, ref.id, meta?.id, meta?.imdbId, extras?.tmdbId].compactMap { $0 })
        return ids.contains(m.id) || m.imdbId.map(ids.contains) == true
    }
}

@MainActor enum ReleaseWords {
    /// How long until then, for the button (upcoming-cta.tsx).
    static func soon(_ date: String?, today: String) -> String? {
        guard let d = ReleaseDates.days(to: date, today: today), d > 0 else { return nil }
        return switch d {
        case 1: tr("tomorrow")
        case ..<7: tr("in {d} days", ["d": d])
        case ..<14: tr("next week")
        case ..<60: tr("in {n}wks", ["n": Int((Double(d) / 7).rounded())])
        default: day(date)
        }
    }

    static func day(_ date: String?) -> String? {
        guard let date, let at = try? Date(date, strategy: .iso8601.year().month().day()) else { return nil }
        return at.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language), timeZone: .gmt))
    }
}
