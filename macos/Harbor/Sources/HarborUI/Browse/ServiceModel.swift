import HarborKit
import Observation
import SwiftUI

/// One category of a service, page after page.
@MainActor
@Observable
final class ServiceModel {
    private(set) var films: [TitleRef] = []
    private(set) var shows: [TitleRef] = []
    private(set) var together: [TitleRef] = []
    private(set) var loading = true
    private(set) var filmsDone = false
    private(set) var showsDone = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let titles: ServiceTitles
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ titles: ServiceTitles) { self.titles = titles }

    var done: Bool { filmsDone && showsDone }

    func more(films askFilms: Bool = true, shows askShows: Bool = true) {
        guard task == nil, askFilms && !filmsDone || askShows && !showsDone else { return }
        task = Task { [weak self, titles] in
            let shown = await titles.more(films: askFilms, shows: askShows)
            guard let self else { return }
            let had = together.count
            withAnimation(Motion.quick) {
                if shown.films.count > films.count { films += shown.films.dropFirst(films.count).map(TitleRef.init) }
                if shown.shows.count > shows.count { shows += shown.shows.dropFirst(shows.count).map(TitleRef.init) }
                if shown.together.count > had { together += shown.together.dropFirst(had).map(TitleRef.init) }
                filmsDone = shown.filmsDone; showsDone = shown.showsDone; failure = shown.failure
                loading = false
            }
            task = nil
            if failure == nil, !done, together.count == had { more(films: askFilms, shows: askShows) }
        }
    }
}
