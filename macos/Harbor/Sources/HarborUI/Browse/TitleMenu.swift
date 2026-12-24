import AppKit
import HarborKit
import SwiftUI

/// What a right click on a card offers (context-menu.tsx). A child gets only the title's page.
struct TitleMenu: View {
    let model: AppModel
    let session: BrowseSession
    let title: TitleRef
    var plays = true

    var body: some View {
        if plays { Button(model.playWord(title), systemImage: "play") { model.playTitle(title) } }
        Button(tr("View details"), systemImage: "info.circle") { model.open(title) }
        if !session.isKid {
            PanelRule()
            SaveMenuItem(model: model, session: session, title: title)
            if title.isMovie {
                let seen = session.isWatched(title)
                Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") { model.markFilm(title, !seen) }
            }
            if !title.isMovie {
                let _ = model.askSeen(title)
                let seen = session.showsSeen[title.id] ?? false
                Button(seen ? tr("Mark released episodes as unwatched") : tr("Mark released episodes as watched"), systemImage: seen ? "eye.slash" : "eye") { model.markShow(title, !seen) }
            }
            CollectionsMenu(model: model, session: session, title: title)
            PanelRule()
            if model.queueBelongs { QueueMenuItems(model: model, title: title) }
            if model.canDownload { Button(tr("Download"), systemImage: "arrow.down.to.line") { model.chooseDownload(title) } }
            PanelRule()
            Button(tr("Share as link"), systemImage: "link") { model.copyLink(title) }
            if model.extras.party.joined { Button(tr("Bring friends here"), systemImage: "person.badge.plus") { model.extras.party.bring(title) } }
            if title.poster != nil {
                PanelMenu(tr("Poster"), systemImage: "photo") { PictureMenuItems(model: model, picture: title.poster, name: title.name) }
            }
            if !title.isMovie {
                let _ = model.askDroppable(title)
                if let s = session.droppable[title.id] {
                    PanelRule()
                    Button(tr("Drop show"), systemImage: "nosign", role: .destructive) { model.askToDrop(title, s) { session.droppable[title.id] = nil } }
                }
            }
        }
    }
}

struct SaveMenuItem: View {
    let model: AppModel
    let session: BrowseSession
    let title: TitleRef

    var body: some View {
        let saved = session.isSaved(title)
        Button(saved ? tr("Remove from watchlist") : tr("Add to watchlist"), systemImage: saved ? "bookmark.slash" : "bookmark") { model.save(title, !saved) }
    }
}

/// The profile's collections, ticked where they have the title.
struct CollectionsMenu: View {
    let model: AppModel
    let session: BrowseSession
    let title: TitleRef

    var body: some View {
        PanelMenu(tr("Add to collection"), systemImage: "rectangle.stack.badge.plus") {
            Button(tr("New collection"), systemImage: "plus") { model.editing = CollectionDraft(adding: title) }
            PanelRule()
            MyListChoice(model: model, title: title)
            ForEach(session.mine) { c in
                let there = c.contains(title.id)
                PanelChoice(c.name, on: there) { model.put(title, in: c, !there) }
            }
        }
    }
}
