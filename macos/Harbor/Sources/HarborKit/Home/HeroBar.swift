import Foundation

// What is good enough to stand large on Home: something well thought of, that can be watched at
// home in a proper copy today. A film still in cinemas has only recordings of the screen.

/// TV genres that are never featured: news, reality, soap and talk.
private let heroNever: Set<Int> = [10763, 10764, 10766, 10767]
private let heroNeverNamed: Set<String> = ["News", "Reality-TV", "Talk-Show"]
private let heroScore = 6.5, heroVotes = 100, heroShowVotes = 50, heroNewVotes = 20
/// A series this young has not been voted on much yet.
private let heroNewDays = 90
/// A film this long out is at home, whether or not TMDB says when it got there.
private let heroLongOut = 180
/// How far down a list a title is looked for, and how many of those are asked about.
private let heroDeep = 20, heroAsked = 10

extension Browsing {
    private func wellThoughtOf(_ t: BrowseTitle) -> Bool {
        guard let date = t.releaseDate, date <= clock.utcDate(), heroNever.isDisjoint(with: t.genreIds), t.score >= heroScore else { return false }
        if t.kind == "movie" { return t.votes >= heroVotes }
        return t.votes >= (date >= clock.utcDate(-heroNewDays) ? heroNewVotes : heroShowVotes)
    }

    /// A list that starts somewhere else each day.
    private func todays<T>(_ list: [T]) -> [T] {
        guard !list.isEmpty else { return [] }
        let at = clock.dayIndex % list.count
        return Array(list[at...] + list[..<at])
    }

    /// The titles of a TMDB list that may stand large, in today's order.
    func heroWorthy(_ list: [BrowseTitle]) async -> [Meta] {
        let today = todays(Array(list.filter(wellThoughtOf).prefix(heroDeep)))
        return await kept(Array(today.prefix(heroAsked))) { t in
            t.kind != "movie" || (t.releaseDate ?? "") <= clock.utcDate(-heroLongOut) ? true : await atHome(number: String(t.number))
        }.map(\.meta)
    }

    /// The same bar for a list that says neither votes nor, always, a day (Trakt, Simkl, Loaf's own top lists).
    func heroWatchable(_ list: [Meta]) async -> [Meta] {
        await kept(Array(list.prefix(heroDeep))) { m in
            if let score = m.imdbRating.flatMap(Double.init), score < heroScore { return false }
            if !heroNeverNamed.isDisjoint(with: m.genres) { return false }
            if m.type != "movie" { return true }
            let day = m.released.map { String($0.prefix(10)) }, year = m.releaseInfo.flatMap { Int($0.prefix(4)) }
            if let day, day <= clock.utcDate(-heroLongOut) { return true }
            if day == nil, let year, year < clock.wall().year { return true }
            guard tmdb.hasKey, let (_, number, _) = await tmdbNumber(m.id, m.type) else { return false }
            return await atHome(number: number)
        }
    }

    /// Out on a disc or online by today, anywhere. No answer counts as no.
    private func atHome(number: String) async -> Bool {
        guard let o = try? await tmdb.get("movie/\(number)", ["append_to_response": "release_dates"]) else { return false }
        let today = clock.utcDate()
        if let first = o.content("release_date"), first <= clock.utcDate(-heroLongOut) { return true }
        return (o["release_dates"]?["results"]?.array ?? []).contains { country in
            (country["release_dates"]?.array ?? []).contains { r in
                guard let type = r["type"]?.looseInt, type == 4 || type == 5, let at = r["release_date"]?.content else { return false }
                return String(at.prefix(10)) <= today
            }
        }
    }

    /// `list` without what `may` turns down, asked about side by side, in the same order.
    private func kept<T: Sendable>(_ list: [T], may: @escaping @Sendable (T) async -> Bool) async -> [T] {
        await withTaskGroup(of: (Int, Bool).self) { group in
            for (i, t) in list.enumerated() { group.addTask { (i, await may(t)) } }
            var yes = Set<Int>()
            for await (i, passes) in group where passes { yes.insert(i) }
            return list.indices.filter(yes.contains).map { list[$0] }
        }
    }
}
