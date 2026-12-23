import HarborKit
import SwiftUI

extension Place {
    /// The sidebar's groups, in the released app's order (sidebar-items.ts).
    enum Group: CaseIterable {
        case browse, library, more

        var title: String? {
            switch self {
            case .browse: nil
            case .library: tr("Library")
            case .more: tr("More")
            }
        }

        var places: [Place] {
            switch self {
            case .browse: [.home, .discover, .movies, .shows, .kids, .anime, .live, .sports, .vod]
            case .library: [.library, .collections, .downloads, .calendar]
            case .more: [.catalogs, .addons]
            }
        }
    }

    public var title: String {
        switch self {
        case .home: tr("nav.home")
        case .discover: tr("nav.discover")
        case .movies: tr("nav.movies")
        case .shows: tr("nav.shows")
        case .kids: tr("nav.kids")
        case .anime: tr("nav.anime")
        case .live: tr("nav.live")
        case .sports: tr("nav.sports")
        case .vod: tr("nav.playlists")
        case .library: tr("nav.library")
        case .collections: tr("Collections")
        case .downloads: tr("nav.downloads")
        case .calendar: tr("nav.calendar")
        case .catalogs: tr("nav.catalogs")
        case .addons: tr("nav.addons")
        }
    }

    public var symbol: String {
        switch self {
        case .home: "house"
        case .discover: "safari"
        case .movies: "film"
        case .shows: "tv"
        case .kids: "popcorn"
        case .anime: ""
        case .live: "antenna.radiowaves.left.and.right"
        case .sports: "sportscourt"
        case .vod: "play.rectangle.on.rectangle"
        case .library: "books.vertical"
        case .collections: "rectangle.stack"
        case .downloads: "arrow.down.circle"
        case .calendar: "calendar"
        case .catalogs: "square.grid.2x2"
        case .addons: "puzzlepiece.extension"
        }
    }

    /// Its key among the tabs a profile can lock (lockable-tabs.ts); the rest can't be.
    var lock: String? {
        switch self {
        case .discover, .movies, .shows, .anime, .sports, .library, .calendar, .catalogs, .addons: rawValue
        case .live: "liveTv"
        case .home, .kids, .vod, .collections, .downloads: nil
        }
    }
}

/// Which places a profile's sidebar has: a kid's own page and nothing else, without the tabs a
/// PIN holds, without what the profile hid, under the names and in the order it chose
/// (navigation-policy.ts).
struct SidebarPlaces: Equatable {
    struct Entry: Identifiable, Equatable {
        var place: Place
        var title: String
        var id: Place { place }
    }

    var groups: [(group: Place.Group, entries: [Entry])]

    static func == (a: SidebarPlaces, b: SidebarPlaces) -> Bool { a.all == b.all }

    var all: [Entry] { groups.flatMap(\.entries) }

    init(profile: Profile?, locked: Bool, settings: JSON.Object?, sports: Bool = false) {
        let nav = settings?["navCustomization"]?.object
        func names(_ k: String) -> [String] { (nav?[k]?.array ?? []).compactMap(\.text) }
        let order = names("order"), hidden = Set(names("hidden")), renamed = nav?["renamed"]?.object
        let noAnime = settings?["hideContent"]?.object?["anime"]?.text == "true", noLive = settings?["hideContent"]?.object?["liveTv"]?.text == "true"
        let films = settings?["showPlaylistsTab"]?.text == "true"
        groups = Place.Group.allCases.map { group in
            let places = group.places.filter { p in
                if profile?.kid == true { return p == .kids }
                if p == .kids || hidden.contains(p.rawValue) || (p == .anime && noAnime) || (p == .live && noLive) || (p == .vod && !films) || (p == .sports && !sports) { return false }
                return !(locked && (p.lock.map { profile?.lockedTabs.contains($0) ?? false } ?? false))
            }
            let rank = Dictionary(order.enumerated().map { ($1, $0) }) { a, _ in a }
            let sorted = places.enumerated().sorted { a, b in
                (rank[a.element.rawValue] ?? 1000 + a.offset) < (rank[b.element.rawValue] ?? 1000 + b.offset)
            }.map(\.element)
            return (group, sorted.map { Entry(place: $0, title: renamed?[$0.rawValue]?.text?.nilIfEmpty ?? $0.title) })
        }.filter { !$0.entries.isEmpty }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// A place's mark. Anime's gate is drawn: there is no system symbol of one (harbor.anime).
struct PlaceIcon: View {
    let place: Place

    var body: some View {
        if place == .anime {
            Torii().stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)).frame(width: 16, height: 14)
        } else {
            Image(systemName: place.symbol)
        }
    }
}

struct Torii: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.move(to: at(0, 0.04))
        p.addQuadCurve(to: at(1, 0.04), control: at(0.5, 0.26))
        p.move(to: at(0.1, 0.4))
        p.addLine(to: at(0.9, 0.4))
        p.move(to: at(0.24, 0.17))
        p.addLine(to: at(0.2, 1))
        p.move(to: at(0.76, 0.17))
        p.addLine(to: at(0.8, 1))
        p.move(to: at(0.5, 0.17))
        p.addLine(to: at(0.5, 0.4))
        return p
    }
}
