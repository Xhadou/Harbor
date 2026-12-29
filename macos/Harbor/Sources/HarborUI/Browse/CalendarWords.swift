import HarborKit

/// Why a month has nothing in it (empty-states.tsx).
@MainActor
enum CalendarWords {
    static func quiet(_ calendar: CalendarModel, nothingSaved: Bool) -> (String, String) {
        // There is something, but not for what was picked.
        if !calendar.releases.isEmpty {
            if calendar.onlySaved, calendar.source != .library, calendar.count(.all) == 0 { return (tr("Nothing this month"), tr("Nothing from your library lands this month. Toggle Watchlist off to see all releases.")) }
            let kind = switch calendar.kind { case .movie: tr("movies"); case .tv: tr("TV"); case .anime, .all: tr("anime") }
            return (tr("Nothing this month"), tr("No {kind} releases this month. Try a different filter.", ["kind": kind]))
        }
        switch calendar.source {
        case .library where nothingSaved: return (tr("Nothing from your library this month"), tr("Save shows and films to your library and their dates show up here."))
        case .library: return (tr("Nothing from your library this month"), tr("Your saved shows have no episodes scheduled for this month. Switch to All upcoming to browse the full release calendar."))
        case .trakt: return (tr("Nothing on Trakt this month"), tr("Trakt has no upcoming releases for your watchlist this month. Past months and dates more than six months out aren't covered by Trakt's calendar feed."))
        case .anticipated: return (tr("Nothing anticipated this month"), tr("None of Trakt's most-anticipated upcoming releases land in this month. Try a different month."))
        case .simkl: return (tr("Nothing on Simkl this month"), tr("Your Simkl plan-to-watch list has no episodes airing this month. Switch to All upcoming to browse everything."))
        case .premieres: return (tr("No Simkl premieres this month"), tr("Simkl lists no new shows or anime premiering this month. Try a different month."))
        case .anime where calendar.dubbed: return (tr("No dubbed episodes this month"), tr("The dub schedule has no episodes releasing this month. Try a different month."))
        case .anime: return (tr("Nothing airing this month"), tr("AniList has no anime episodes scheduled to air this month. Try a different month."))
        case .all, .custom: return (tr("Nothing this month"), tr("TMDB has no notable releases for this month and region."))
        }
    }
}
