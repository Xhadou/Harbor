import HarborKit
import SwiftUI

extension Party {
    /// Where the host is, for someone who isn't the host.
    var hostPlace: RoomPlace? { joined && !hosting ? room.host.flatMap { places[$0] } : nil }

    /// What the page in front is called when the others are called to it; nil for one they can't be.
    var bringsTo: (label: String, summons: RoomSummons)? {
        guard joined, !app.center.isOpen else { return nil }
        if let page = app.pages.last?.page {
            guard case .addon(let a) = page, let id = a.manifestId else { return nil }
            let name = AddonManager.nameOf(a.descriptor)
            return (name, RoomSummons(addon: id, label: name))
        }
        guard let kind = PartyRoutes.kind(app.place.rawValue), let word = PartyRoutes.label(kind) else { return nil }
        return (tr(word), RoomSummons(view: kind, label: tr(word)))
    }

    func answer(page s: RoomSummons) {
        if let id = s.addon { openAddon(id) } else { app.goTo(place(s.view ?? "") ?? .home) }
    }

    func place(_ kind: String) -> Place? { PartyRoutes.place(kind).flatMap(Place.init(rawValue:)) }

    /// The page of an addon by its own id: the profile's copy, else the directory's. The Addons page where neither has it.
    private func openAddon(_ id: String) {
        let desk = app.extras.addons
        Task {
            if app.center.shelf == nil { await app.readShelf() }
            if desk.own(id) == nil, desk.index.isEmpty { await desk.open() }
            if let own = desk.own(id) { app.open(.addon(DirectoryAddon(descriptor: own))) } else if let a = desk.index[id] { app.open(.addon(a)) } else { app.goTo(.addons) }
        }
    }

    func goToHost() {
        guard let at = hostPlace else { return }
        switch at.kind {
        case "player", "picker":
            guard let film = at.film else { return }
            follow(film, movie: at.movie)
        case "meta":
            guard let film = at.film else { return }
            app.open(TitleRef(id: film.id, type: at.movie ? "movie" : "series", name: film.title ?? "", poster: film.poster))
        case "person": if let n = at.about.flatMap(Int.init) { app.open(.person(PersonRef(number: n, name: "", photo: nil))) }
        case "service": if let s = StreamingService.all.first(where: { $0.key == at.about }) { app.open(.service(s)) }
        case "addon-detail": if let id = at.about { openAddon(id) }
        case "settings": app.openSettings()
        default: if let p = place(at.kind) { app.goTo(p) }
        }
    }
}

/// The party's lines in the menu of a page's empty space.
struct PartyPageItems: View {
    let party: Party

    var body: some View {
        if party.hostPlace != nil {
            Button(tr("Go to host"), systemImage: "location.north.line") { party.goToHost() }
        }
        if let to = party.bringsTo {
            Button(tr("Bring friends to {label}", ["label": to.label]), systemImage: "person.badge.plus") { party.bring(to: to.summons) }
        }
        if party.hostPlace != nil || party.bringsTo != nil { PanelRule() }
    }
}
