import HarborKit
import SwiftUI

/// What a search is narrowed to. Anime stands apart in the whole list, and is a film or a show here: six don't fit a phone.
enum SearchScope: String, CaseIterable, Identifiable {
    case all, movies, shows, people, collections
    var id: String { rawValue }

    @MainActor var name: String {
        switch self {
        case .all: tr("All"); case .movies: tr("Movies"); case .shows: tr("Shows")
        case .people: tr("People"); case .collections: tr("Collections")
        }
    }

    /// What a profile can narrow to: the places it has, and people where there is someone to ask about them. A child finds
    /// films and shows, and nothing else.
    static func offered(_ places: Set<Place>, kid: Bool, people: Bool) -> [SearchScope] {
        if kid { return [.all, .movies, .shows] }
        return allCases.filter {
            switch $0 {
            case .all: true
            case .people: people
            case .movies: places.contains(.movies)
            case .shows: places.contains(.shows)
            case .collections: places.contains(.collections)
            }
        }
    }
}

/// Everything the sources found, as the model has it.
struct SearchFound: Equatable {
    var person: PersonRef?
    var top: TitleRef?
    var people: [PersonRef] = []
    var groups: [SearchModel.Group] = []
    var sagas: [Saga] = []
    var own: [TitleCollection] = []
}

/// One list of it: the best match, then films, shows, anime, people, collections and what else the addons have.
struct SearchList: Equatable {
    enum Item: Identifiable, Equatable {
        case title(TitleRef), person(PersonRef), saga(Saga), own(TitleCollection)
        var id: String {
            switch self { case .title(let t): t.id; case .person(let p): p.id; case .saga(let s): "saga\(s.id)"; case .own(let c): "own\(c.id)" }
        }
    }

    struct Part: Identifiable, Equatable {
        var id: String
        /// What all of it is found under; nil for an addon's, which is all there.
        var scope: SearchScope?
        /// An addon's name, or "Anime"; the scope's otherwise.
        var name: String?
        var items: [Item]
        /// Cut short here.
        var more = false
    }

    var best: Item?
    var parts: [Part] = []
    var isEmpty: Bool { best == nil && parts.isEmpty }

    private static let most = 4

    /// `locked`: the places a PIN holds, whose titles aren't found either.
    @MainActor init(_ f: SearchFound, scope: SearchScope, locked: Set<Place> = []) {
        // An addon can have channels and matches among its own: neither is anywhere on the phone.
        func may(_ t: TitleRef) -> Bool {
            guard t.type == "movie" || t.type == "series" || t.type == "anime" else { return false }
            if AnimeEntry(t.id) != nil || t.type == "anime", locked.contains(.anime) { return false }
            return !locked.contains(t.isMovie ? .movies : .shows)
        }
        func group(_ k: SearchModel.Kind) -> [TitleRef] { f.groups.filter { $0.kind == k }.flatMap(\.items).filter(may) }
        let addons = f.groups.filter { if case .addon = $0.kind { true } else { false } }
        let anime = locked.contains(.anime) ? [] : group(.anime)
        let collections = f.own.map(Item.own) + f.sagas.map(Item.saga)

        guard scope == .all else {
            var seen = Set<String>()
            func whole(_ k: SearchModel.Kind, films: Bool) -> [Item] {
                (group(k) + anime.filter { $0.isMovie == films } + addons.flatMap(\.items).filter { may($0) && $0.isMovie == films }).filter { seen.insert($0.id).inserted }.map(Item.title)
            }
            let items: [Item] = switch scope {
            case .all: []
            case .movies: whole(.movies, films: true)
            case .shows: whole(.shows, films: false)
            case .people: f.people.map(Item.person)
            case .collections: collections
            }
            parts = items.isEmpty ? [] : [Part(id: scope.rawValue, scope: scope, items: items)]
            return
        }

        let hiddenAnime = locked.contains(.anime) ? Set(f.groups.filter { $0.kind == .anime }.flatMap(\.items).map(\.id)) : []
        best = f.person.map(Item.person) ?? f.top.flatMap { may($0) && !hiddenAnime.contains($0.id) ? .title($0) : nil }
        func part(_ scope: SearchScope, id: String? = nil, name: String? = nil, _ all: [Item]) -> Part? {
            let rest = all.filter { $0.id != best?.id }
            return rest.isEmpty ? nil : Part(id: id ?? scope.rawValue, scope: scope, name: name, items: Array(rest.prefix(Self.most)), more: rest.count > Self.most)
        }
        parts = [part(.movies, group(.movies).map(Item.title)), part(.shows, group(.shows).map(Item.title)), part(.shows, id: "anime", name: tr("Anime"), anime.map(Item.title)),
                 part(.people, f.people.map(Item.person)), part(.collections, collections)].compactMap { $0 }
        parts += addons.compactMap { g in
            let items = g.items.filter { may($0) && $0.id != best?.id }.map(Item.title)
            return items.isEmpty ? nil : Part(id: g.id, name: g.title, items: items)
        }
    }
}

extension AppModel {
    /// The places the profile's PIN holds just now.
    var heldPlaces: Set<Place> { locksHold ? Set(Place.allCases.filter { $0.lock.map { active?.lockedTabs.contains($0) == true } ?? false }) : [] }

    /// What is looked for while the locks are lifted isn't written down where it can be read once they hold again.
    var keepsSearches: Bool { locksHold || active.map { $0.lockedTabs.isEmpty || !pins.has($0.syncId) } ?? false }
}

/// The film series by the name that is typed.
@MainActor
@Observable
final class SagaFinds {
    private(set) var found: [Saga] = []

    /// Called off by whoever asks, when the words change.
    func look(_ text: String, _ session: BrowseSession) async {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count > 1, session.hasKey, !session.isKid, PastedLink(q) == nil else { return take([]) }
        let answer = await session.browsing.sagas(.search(q)).more()
        guard !Task.isCancelled else { return }
        take(answer.found)
    }

    private func take(_ s: [Saga]) { if s != found { withAnimation(Motion.quick) { found = s } } }
}
