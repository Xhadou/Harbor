import HarborKit
import Observation
import SwiftUI

/// What the Catalogues page is narrowed to and what its rows have loaded. It stays while the app runs, so
/// the page is as it was left.
@MainActor
@Observable
final class CatalogueDesk {
    @ObservationIgnored let app: AppModel
    var query = ""
    /// Nil: every one.
    var type: String?
    var addon: String?
    var arranging = false
    /// The line that opens one catalogue in full: its type, the catalogue, a genre of it.
    var browseType: String?
    var browseKey: String?
    var genre: String?
    /// Which pages each is pinned to as a row.
    private(set) var pins: PinnedCatalogues
    /// Said beside a catalogue that found no more room.
    var full: String?
    @ObservationIgnored private var grids: [String: GridModel] = [:]
    @ObservationIgnored private weak var from: BrowseSession?

    init(app: AppModel) { self.app = app; pins = PinnedCatalogues(app.store) }

    /// The pins were changed outside this page.
    func again() { pins = PinnedCatalogues(app.store) }

    // MARK: The list

    var list: CatalogueList {
        let all = AddonCatalogue.of(app.browse?.descriptors ?? [])
        let filter = CatalogueList.Filter(query: query, type: type, addon: addon)
        let list = CatalogueList(all, filter: filter, pinned: pinned, hidden: Set(hidden))
        // An addon that was filtered by has gone: everything again.
        guard type.map(list.types.contains) == false || addon.map({ a in list.addons.contains { $0.name == a } }) == false else { return list }
        return CatalogueList(all, filter: .init(query: query), pinned: pinned, hidden: Set(hidden))
    }

    private var pinned: [String] { app.setting("catalogsPinned")?.array?.compactMap(\.string) ?? [] }
    private var hidden: [String] { app.setting("catalogsHidden")?.array?.compactMap(\.string) ?? [] }

    func isPinned(_ c: AddonCatalogue) -> Bool { pinned.contains(c.key) }
    func isHidden(_ c: AddonCatalogue) -> Bool { hidden.contains(c.key) }
    func pin(_ c: AddonCatalogue) { write("catalogsPinned", CatalogueList.flip(pinned, c.key)) }
    func hide(_ c: AddonCatalogue) { write("catalogsHidden", CatalogueList.flip(hidden, c.key)) }
    /// Past the next one there is to see: a pinned one of an addon that has gone keeps its place unseen.
    func move(_ c: AddonCatalogue, by: Int, among seen: [AddonCatalogue]) {
        guard let i = seen.firstIndex(of: c), seen.indices.contains(i + by) else { return }
        var next = pinned
        repeat { next = CatalogueList.move(next, c.key, by: by) } while next.firstIndex(of: c.key).map { a in
            next.firstIndex(of: seen[i + by].key).map { b in by < 0 ? a > b : a < b } ?? false
        } ?? false
        write("catalogsPinned", next)
    }

    private func write(_ key: String, _ list: [String]) {
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { app.change(key, .array(list.map(JSON.string))) }
    }

    // MARK: Rows on other pages

    func toggle(_ c: AddonCatalogue, _ section: PinnedCatalogues.Section) {
        pins = PinnedCatalogues(app.store)
        let next = pins.sections(c.key).symmetricDifference([section])
        let fits = pins.pin(c, to: next)
        withAnimation(Motion.quick) { full = fits ? nil : c.key }
        guard fits else { return }
        pins.save(app.store)
        switch section {
        case .home: app.refreshHome()
        case .movies: app.browse?.refresh([.movies])
        case .shows: app.browse?.refresh([.shows])
        case .anime: app.browse?.refresh([.anime])
        }
    }

    // MARK: Titles

    /// A catalogue's titles; its row and its page are one list.
    func grid(_ c: AddonCatalogue, genre: String? = nil) -> GridModel? {
        guard let b = app.browse else { return nil }
        if from !== b { grids = [:]; from = b }
        let key = "\(c.base)|\(c.key)|\(genre ?? "")"
        if let g = grids[key] { return g }
        let g = GridModel(b.browsing.grid(of: c, genre: genre))
        grids[key] = g
        return g
    }

    func open(_ c: AddonCatalogue, genre: String? = nil) { app.open(.list(.catalogue(c, genre: genre))) }

    static func label(_ type: String) -> String {
        switch type {
        case "movie": tr("Movies")
        case "series": tr("Series")
        case "anime": tr("Anime")
        case "tv": tr("TV")
        case "channel": tr("Channels")
        default: type.prefix(1).uppercased() + type.dropFirst()
        }
    }
}
