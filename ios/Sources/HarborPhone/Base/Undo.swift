import HarborKit
import SwiftUI

/// Something was removed, and can be brought back while this is shown. Or another thing to be told with one way on.
struct UndoOffer: Identifiable {
    let id = UUID()
    let words: String
    let symbol: String
    var action = tr("Undo")
    let back: () -> Void
}

extension AppModel {
    /// Off the watchlist, wherever the profile keeps it; the way back is offered.
    func takeOff(_ t: TitleRef) {
        guard let b = browse else { return }
        Task {
            switch await b.save(t, false) {
            case .done: if browse === b { desk.offer(tr("Removed from watchlist"), "bookmark.slash") { [weak self] in self?.save(t, true) } }
            case .locked: say(tr(System.cannotWrite), "lock")
            case .failed: say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
            }
        }
    }

    /// Out of a collection, whose order comes back with it.
    func takeOut(_ id: String, of c: TitleCollection) {
        changed(c) { b throws(MyCollections.Failure) in _ = try b.collections.remove(id, from: c.id) } then: {
            desk.offer(tr("Removed from \"{name}\"", ["name": c.name]), "rectangle.stack") { [weak self] in
                self?.changed(c) { b throws(MyCollections.Failure) in try b.collections.save(c) } then: {}
            }
        }
    }

    /// The collection itself, with its rows on the pages.
    func takeAway(_ c: TitleCollection) {
        var gone: MyCollections.Removed?
        changed(c) { b throws(MyCollections.Failure) in gone = try b.collections.removed(c.id, rows: b.collectionRows) } then: {
            guard let gone else { return }
            desk.offer(tr("Collection deleted"), "trash") { [weak self] in
                self?.changed(c) { b throws(MyCollections.Failure) in try b.collections.putBack(gone, rows: b.collectionRows) } then: {}
            }
        }
    }

    func changed(_ c: TitleCollection, _ change: (BrowseSession) throws(MyCollections.Failure) -> Void, then: () -> Void) {
        guard let b = browse else { return }
        do throws(MyCollections.Failure) {
            try change(b)
            withAnimation(Motion.open) { b.reloadCollections() }
            collectionsOnHome()
            b.refresh([.movies, .shows, .anime])
            then()
        } catch { say(CollectionWords.why(error), "exclamationmark.triangle") }
    }

    /// A title's history, from where it is kept (`HistoryPlace`). There is no way back from it, so it is asked about.
    func clearHistory(_ e: LibraryEntry, at place: HistoryPlace) {
        desk.question = Question(title: tr("Remove from history?"), text: tr("Where you were in \"{name}\" is forgotten too.", ["name": e.item.name]), action: tr("Remove"), danger: true) { [weak self] in
            guard let self, let b = browse, let p = active else { return }
            let done: Bool
            switch place {
            case .stremio: done = (try? await b.titles.clearHistory(e.id)) == true
            case .harbor:
                let t = nowMs()
                done = await vault.keep(p.syncId, [.forgotten(ids: e.ids, at: nil, t: t)])
                if done { watching.forget(e.ids, nil, whole: true, t: t) }
            }
            guard browse === b else { return }
            if done { await b.loadLibrary() } else { say(place == .harbor ? tr(System.cannotWrite) : tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle") }
        }
    }
}

extension MyCollections {
    struct Removed: Sendable { let stored: JSON; let pages: Set<CollectionRows.Page> }

    func removed(_ id: String, rows: CollectionRows) throws(Failure) -> Removed {
        let pages = rows.pages(with: id), stored = try delete(id)
        rows.purge(id)
        return Removed(stored: stored, pages: pages)
    }

    func putBack(_ r: Removed, rows: CollectionRows) throws(Failure) {
        try putBack(r.stored)
        guard let id = r.stored["id"]?.string else { return }
        let known = all.map(\.id)
        // A page that was filled up meanwhile goes without it.
        for p in r.pages { _ = try? rows.set(id, on: p, true, known: known) }
    }
}
