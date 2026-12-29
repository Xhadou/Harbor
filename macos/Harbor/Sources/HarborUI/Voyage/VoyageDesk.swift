import HarborKit
import Observation
import SwiftUI

/// The profile's voyage (voyage/store.ts): what Discover's card shows and does. Each profile has its own.
@MainActor
@Observable
final class VoyageDesk {
    private(set) var book = VoyageBook(nil)
    /// The card is open on Discover.
    private(set) var isOpen = false
    /// The direction whose films are being gathered.
    private(set) var charting: String?
    /// There was nothing to be had that way.
    private(set) var refused = false
    var length = 5
    /// The boat leaves, with these on board.
    private(set) var launch: [Passenger]?

    struct Passenger { let poster: String?; let rect: CGRect }

    /// Where the posters stand that board the boat; written as they move, read when it leaves.
    @ObservationIgnored let quay = FrameBook()
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var who: String?
    @ObservationIgnored private var gathering: Task<Void, Never>?
    @ObservationIgnored private var numbers: [String: Task<Int?, Never>] = [:]
    @ObservationIgnored private var liked: [String: Task<[Meta], Never>] = [:]
    /// What viewers of a film like, once it is known.
    @ObservationIgnored private var related: [String: [Meta]] = [:]
    @ObservationIgnored private var credits: [String: Task<CriticFacts?, Never>] = [:]

    init(app: AppModel) { self.app = app }

    /// Discover opens: with the voyage of whoever is here now.
    func enter() {
        guard let p = app.active?.syncId, p != who else { return }
        gathering?.cancel()
        (who, charting, refused, isOpen, launch, length) = (p, nil, false, false, nil, 5)
        book = VoyageBook(app.store.string(VoyageBook.key(p)))
        (numbers, liked, related, credits) = ([:], [:], [:], [:])
    }

    /// A back-up was put back.
    func reread() { who = nil; enter() }

    private func save() { if let who { app.store.set(book.text, for: VoyageBook.key(who)) } }

    private var seen: SeenTitles { app.browse?.seen ?? SeenTitles(ids: [], names: []) }
    private func move(_ change: () -> Void) { withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion), change) }

    func open() { move { isOpen = true }; ahead() }
    func close() { if isOpen { move { isOpen = false; refused = false } } }

    // MARK: Building it

    func begin(_ theme: VoyageTheme) {
        guard charting == nil, let b = app.browse else { return }
        let me = who, length = length
        withAnimation(Motion.quick) { (charting, refused) = (theme.id, false) }
        gathering = Task {
            let pool = await b.browsing.voyagePool(theme, seen: seen, live: !app.flag("addonOnlyMetadata"))
            guard !Task.isCancelled, me == who else { return }
            move { refused = !book.begin(theme, length: length, pool: pool, seen: seen); charting = nil }
            save(); ahead()
        }
    }

    func choose(_ m: Meta) {
        guard let v = book.active else { return }
        let known = related[m.id], picks = v.route.count + 1
        move { book.choose(m.id, related: known, seen: seen) }
        save()
        if known == nil, let asked = ask(m) {
            let me = who
            Task {
                let l = await asked.value
                guard me == who else { return }
                move { book.learn(l, after: m.id, voyage: v.id, picks: picks, seen: seen) }
                save(); ahead()
            }
        }
        ahead()
    }

    func undo() { move { book.undo(seen: seen) }; save(); ahead() }

    func others() {
        guard let v = book.active, let theme = v.theme, let b = app.browse else { return }
        var enough = true
        move { enough = book.others(seen: seen) }
        save(); ahead()
        guard !enough, !app.flag("addonOnlyMetadata") else { return }
        let me = who, round = book.nextRound
        gathering?.cancel()
        gathering = Task {
            let more = await b.browsing.deeperVoyagePool(theme, round: round, seen: seen)
            guard !Task.isCancelled, me == who else { return }
            move { book.add(more, round: round, voyage: v.id, seen: seen) }
            save(); ahead()
        }
    }

    func end() { gathering?.cancel(); gathering = nil; move { book.end() }; save() }

    // MARK: What is asked for before it is needed

    /// What viewers of each of the three like is asked for while they are looked at.
    private func ahead() {
        guard isOpen, let v = book.active, v.phase == .building else { return }
        for m in v.choices { _ = ask(m) }
    }

    private func ask(_ m: Meta) -> Task<[Meta], Never>? {
        guard let b = app.browse, b.hasKey else { return nil }
        if let t = liked[m.id] { return t }
        let number = number(m, b)
        let t = Task<[Meta], Never> {
            guard let n = await number.value else { return [] }
            let l = await b.browsing.voyageRelated(n)
            related[m.id] = l
            return l
        }
        liked[m.id] = t
        return t
    }

    private func number(_ m: Meta, _ b: BrowseSession) -> Task<Int?, Never> {
        if let t = numbers[m.id] { return t }
        let t = Task<Int?, Never> {
            if m.id.hasPrefix("tmdb:") { return m.id.split(separator: ":").last.flatMap { Int($0) } }
            return (try? await b.browsing.title(imdb: m.id, type: "movie"))??.number
        }
        numbers[m.id] = t
        return t
    }

    var tellsCredits: Bool { app.browse?.hasKey == true }

    /// Who made a film and who is in it.
    func credits(_ m: Meta) async -> CriticFacts? {
        guard let b = app.browse, b.hasKey else { return nil }
        if let t = credits[m.id] { return await t.value }
        let number = number(m, b)
        let t = Task<CriticFacts?, Never> {
            guard let n = await number.value else { return nil }
            return await b.browsing.criticFacts(Meta(id: "tmdb:movie:\(n)", type: "movie", name: m.name))
        }
        credits[m.id] = t
        return await t.value
    }

    // MARK: Sailing it

    /// How much of a film was seen, and whether that is all of it (voyage/progress.ts).
    func progress(_ m: Meta) -> Double {
        let ids = [m.id, m.imdbId, app.browse?.ids.imdb(m.id)].compactMap { $0 }
        if let c = app.home.continueWatching.first(where: { ids.contains($0.title.id) }) { return c.progress }
        guard let s = app.browse?.library.history.first(where: { ids.contains($0.item.id) })?.item.state, s.duration > 0 else { return 0 }
        return min(1, Double(s.timeOffset) / Double(s.duration))
    }

    func isDone(_ m: Meta) -> Bool { app.browse?.isWatched(TitleRef(m)) == true || progress(m) >= app.point(m.id) ?? 0.9 }

    /// The film to go on with; the first of them while the boat is still in port.
    var next: Meta? {
        guard let v = book.active else { return nil }
        return v.phase == .sailing ? v.next(isDone) { progress($0) > 0 } : v.picked.first
    }

    func play(_ m: Meta) {
        close()
        let t = TitleRef(m)
        if t.isMovie { app.playTitle(t) } else { app.open(t) }
    }

    /// The next film's sources are looked for while the card is open.
    func lookAhead() {
        guard let m = next, m.type == "movie", let b = app.browse else { return }
        let me = who
        Task {
            let t = await b.resolved(TitleRef(m))
            guard me == who, isOpen else { return }
            app.lookAhead(SourcesRequest(title: t, videoId: t.id))
        }
    }

    /// The posters go aboard, then the first film plays.
    func leave() {
        guard launch == nil, let v = book.active else { return }
        func spot(_ m: Meta) -> CGRect? { [m.id, "slot \(m.id)"].lazy.compactMap { self.quay[$0] }.first { $0.width > 0 } }
        let on = v.picked.compactMap { m in spot(m).map { Passenger(poster: m.poster, rect: $0) } }
        if on.isEmpty || app.reduceMotion { left() } else { withAnimation(Motion.quick) { launch = on } }
    }

    func left() {
        let first = book.active?.picked.first
        book.launch()
        save()
        if let first { play(first) }
        withAnimation(Motion.screen) { launch = nil }
    }
}
