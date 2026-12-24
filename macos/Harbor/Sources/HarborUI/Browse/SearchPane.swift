import HarborKit
import Observation
import SwiftUI

/// Something looked at within the search. Those under it stay as they were left, for going back.
@MainActor
@Observable
final class SearchPane: Identifiable {
    enum Kind { case title(TitleModel), person(PersonModel), series(SeriesShelf), genre(GenreShelf), guide(LiveModel, LiveBrowse) }

    @ObservationIgnored let kind: Kind
    @ObservationIgnored let nav = CardNav()
    @ObservationIgnored let shape = GridShape()
    /// As tall as what is in it.
    var height: CGFloat = 420

    init(_ kind: Kind) { self.kind = kind }

    /// What is opened from it is looked at here as well.
    var explores: Bool {
        switch kind {
        case .title, .person, .series: true
        case .genre, .guide: false
        }
    }

    var art: String? {
        switch kind {
        case .title(let t): t.ref.backdrop
        case .series(let s): s.list?.art ?? s.hit.art
        default: nil
        }
    }
}

/// A film series as TheTVDB lists it, its titles coming in their order.
@MainActor
@Observable
final class SeriesShelf {
    let hit: SeriesHit
    private(set) var list: SeriesList?
    private(set) var items: [TitleRef] = []
    private(set) var loading = true
    private(set) var failed = false

    init(_ hit: SeriesHit) { self.hit = hit }

    func load(_ tvdb: Tvdb) async {
        guard items.isEmpty else { return }
        withAnimation(Motion.quick) { loading = true; failed = false }
        guard let found = await tvdb.list(hit.id), !found.entries.isEmpty else {
            if !Task.isCancelled { withAnimation(Motion.quick) { loading = false; failed = true } }
            return
        }
        withAnimation(Motion.quick) { list = found }
        for start in stride(from: 0, to: found.entries.count, by: 8) {
            let part = Array(found.entries[start..<min(start + 8, found.entries.count)])
            let metas = await withTaskGroup(of: (Int, Meta?).self) { group in
                for (i, e) in part.enumerated() { group.addTask { (i, await tvdb.title(e)) } }
                var out: [Int: Meta] = [:]
                for await (i, m) in group { out[i] = m }
                return out
            }
            if Task.isCancelled { return }
            let had = Set(items.map(\.id)), new = part.indices.compactMap { metas[$0] }.filter { !had.contains($0.id) }.map(TitleRef.init)
            withAnimation(Motion.quick) { items += new }
        }
        withAnimation(Motion.quick) { loading = false; failed = items.isEmpty }
    }
}

/// A genre from the start of the search: films and shows together, and what narrows them.
@MainActor
@Observable
final class GenreShelf {
    let genre: String
    var part = GenreMix.Part.all { didSet { if part != oldValue { begin() } } }
    private(set) var items: [TitleRef] = []
    private(set) var loading = false
    private(set) var done = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let browsing: Browsing
    @ObservationIgnored private var mix: GenreMix
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ genre: String, _ browsing: Browsing) {
        self.genre = genre; self.browsing = browsing
        mix = browsing.mix(genre, .all)
        more()
    }

    private func begin() {
        task?.cancel(); task = nil
        mix = browsing.mix(genre, part)
        items = []; done = false; failure = nil
        more()
    }

    func more() {
        guard task == nil, !done else { return }
        loading = true
        task = Task { [weak self, mix] in
            var shown = await mix.more()
            // A page can hold nothing new.
            while let self, !Task.isCancelled, !shown.done, shown.failure == nil, shown.items.count == items.count { shown = await mix.more() }
            guard let self, !Task.isCancelled else { return }
            withAnimation(Motion.quick) {
                items += shown.items.dropFirst(items.count).map(TitleRef.init)
                done = shown.done; failure = shown.failure; loading = false
            }
            task = nil
        }
    }
}
