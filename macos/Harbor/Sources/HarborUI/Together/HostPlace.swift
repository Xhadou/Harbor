import HarborKit

extension Party {
    /// Where the host of the room is, by what it last said (context-menu.tsx hostLocation).
    var hostPlace: RoomPlace? { joined && !hosting ? room.host.flatMap { places[$0] } : nil }
    var canGoToHost: Bool { hostPlace != nil }

    /// To the page the host is on, out of a film where one plays (navigateToLocation).
    func goToHost() {
        guard let to = hostPlace else { return }
        panelOpen = false
        // What the host watches opens in the player that is up.
        if to.kind == "player" || to.kind == "picker", let film = to.film { return follow(film, movie: to.movie) }
        app.leavePlayer?()
        app.nextFrame { [app] in
            switch to.kind {
            case "meta": if let f = to.film { app.open(TitleRef(id: f.id, type: to.movie ? "movie" : "series", name: f.title ?? "", poster: f.poster)) }
            case "person": if let n = to.about.flatMap(Int.init) { app.open(.person(PersonRef(number: n, name: "", photo: nil))) }
            case "service": if let s = StreamingService.all.first(where: { $0.key == to.about }) { app.open(.service(s)) }
            case "addon-detail" where to.about != nil: self.openAddon(to.about ?? "")
            case "settings": app.openSettings()
            default: app.goTo(Self.place(of: to.kind))
            }
        }
    }

    static func place(of kind: String) -> Place {
        switch kind {
        case "home": .home
        case "anime": .anime
        case "addons", "addon-detail": .addons
        case "queue": .library
        default: .discover
        }
    }
}
