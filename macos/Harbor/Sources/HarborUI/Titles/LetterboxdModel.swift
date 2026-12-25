import HarborKit
import SwiftUI

/// A film on Letterboxd: how the viewer has it there (letterboxd-panel.tsx), and what is written about it (letterboxd-reviews.tsx).
@MainActor @Observable
final class LetterboxdModel {
    static let row = "letterboxd", panel = "letterboxdFilm"
    private static let first = 5

    let imdb: String
    /// Signed in, by this name. A public name alone has no standing and no friends.
    let member: String?
    private let site: Letterboxd
    private let profile: String

    var sort = LetterboxdReviews.Sort.popular { didSet { if sort != oldValue { Task { await read() } } } }
    var friendsOnly = false { didSet { whole = false } }
    var ownLanguage = false { didSet { whole = false } }
    var whole = false
    var revealed = false
    private(set) var film: LetterboxdFilm?
    private(set) var filmMissed = false
    private(set) var changing = false
    /// Nil while they are on their way.
    private(set) var reviews: LetterboxdReviews?
    private(set) var friends: [LetterboxdReview]?
    private var turn = 0
    private var looked = false

    init(_ site: Letterboxd, profile: String, imdb: String, member: String?) { self.site = site; self.profile = profile; self.imdb = imdb; self.member = member }

    func isFor(_ imdb: String, _ member: String?, _ profile: String) -> Bool { self.imdb == imdb && self.member == member && self.profile == profile }

    /// Nothing is asked for until the section is on screen: the reviews are several pages of letterboxd.com.
    func look() {
        guard !looked else { return }
        looked = true
        Task { await read() }
        if member != nil { Task { await stand() } }
    }

    private func stand() async {
        let f = await site.film(profile, imdb: imdb)
        withAnimation(Motion.quick) { film = f; filmMissed = f == nil }
    }

    func read() async {
        turn += 1
        let now = turn
        withAnimation(Motion.quick) { reviews = nil; whole = false }
        let got = await site.reviews(imdb: imdb, sort)
        guard now == turn else { return }
        withAnimation(Motion.quick) { reviews = got }
        guard let member else { return }
        let theirs = await site.friendsReviews(username: member, imdb: imdb)
        if now == turn { withAnimation(Motion.quick) { friends = theirs } }
    }

    /// Those chosen, of which the first few stand open.
    func listed(_ language: String) -> [LetterboxdReview] {
        let all = friendsOnly ? friends ?? [] : reviews?.list ?? []
        return ownLanguage ? all.filter { $0.language?.hasPrefix(language.prefix(2)) == true } : all
    }

    func shown(_ language: String) -> [LetterboxdReview] { let l = listed(language); return whole ? l : Array(l.prefix(Self.first)) }

    /// What the arrow keys step through.
    func stops(veiled: Bool, language: String) -> [String] {
        let l = listed(language), s = shown(language)
        if s.isEmpty { return [] }
        return veiled && !revealed ? ["reveal"] : s.map(\.id) + (l.count > s.count ? ["more"] : [])
    }

    var marks: [String] {
        guard let f = film else { return [] }
        return [f.watch.map { _ in "watched" }, f.like.map { _ in "liked" }, f.save.map { _ in "watchlist" }].compactMap { $0 }
    }

    /// Shown at once, and put back where it isn't taken. The bridge itself answers with the old state for minutes, so it isn't asked again.
    func set(_ m: Letterboxd.Mark, _ on: Bool, _ model: AppModel) {
        change(model) { f in switch m { case .watched: f.watched = on; case .liked: f.liked = on; case .watchlist: f.inWatchlist = on } } send: { [site] in await site.set(m, on, of: $0) }
    }

    /// One to ten, or nil.
    func rate(_ n: Int?, _ model: AppModel) {
        let stars = n.map { Double($0) / 2 }
        change(model) { $0.mine = stars } send: { [site] in await site.rate(stars, $0) }
    }

    private func change(_ model: AppModel, _ edit: (inout LetterboxdFilm) -> Void, send: @escaping (LetterboxdFilm) async -> Bool) {
        guard let was = film, !changing else { return }
        changing = true
        withAnimation(Motion.quick) { edit(&film!) }
        Task {
            if await !send(was) {
                withAnimation(Motion.quick) { film = was }
                model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle")
            }
            changing = false
        }
    }
}

extension TitleModel {
    /// The film on Letterboxd, and its place on PublicMetaDB's list, for a profile connected to them.
    func trackSites(_ model: AppModel) async {
        guard let m = meta, let p = model.active, !p.kid else { return }
        let sites = model.extras.sites, imdb = [trackedIds?.imdb, m.imdbId, m.id].compactMap { $0 }.first { $0.hasPrefix("tt") }
        if sites.letterboxdOn, ref.isMovie, !isAnime, let imdb {
            let member = sites.choice.full ? await sites.letterboxd.session(p.syncId)?.username : nil
            if letterboxd?.isFor(imdb, member, p.syncId) != true { withAnimation(Motion.quick) { letterboxd = LetterboxdModel(sites.letterboxd, profile: p.syncId, imdb: imdb, member: member) } }
        } else if letterboxd != nil { withAnimation(Motion.quick) { letterboxd = nil } }
        guard sites.publicMetaState.connected else { return pmdb = nil }
        let found = try? await sites.publicMeta.standing(p.syncId, m)
        if !pmdbChanging { pmdb = found }
    }

    func togglePublicMeta(_ model: AppModel) {
        guard let was = pmdb, let p = model.active, !pmdbChanging else { return }
        pmdbChanging = true
        pmdb?.on.toggle()
        Task {
            do {
                pmdb = try await model.extras.sites.publicMeta.toggle(p.syncId, was)
                let list = ["list": was.list ?? tr("Watchlist")]
                model.say(was.on ? tr("Removed from {list}", list) : tr("Added to {list}", list), was.on ? "minus" : "checkmark")
            } catch {
                pmdb = was
                model.say((error as? PmdbFailure).map { Words.current.text($0.words) } ?? tr("Couldn't save the change. Try again."), "exclamationmark.triangle")
            }
            pmdbChanging = false
        }
    }
}

@MainActor func openLetterboxd(_ page: String) {
    if let u = URL(string: page), u.scheme == "https", u.host() == "letterboxd.com" || u.host()?.hasSuffix(".letterboxd.com") == true || u.host() == "boxd.it" { System.open(u) }
}
