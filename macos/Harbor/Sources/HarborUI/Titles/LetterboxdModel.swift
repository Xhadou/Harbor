import HarborKit
import SwiftUI

/// What is written about a film on Letterboxd (letterboxd-reviews.tsx).
@MainActor @Observable
final class LetterboxdModel {
    static let row = "letterboxd"
    private static let first = 5

    let imdb: String
    /// The member whose friends wrote some of it, where a name is known.
    let member: String?
    private let site: Letterboxd

    var sort = LetterboxdReviews.Sort.popular { didSet { if sort != oldValue { Task { await read() } } } }
    var friendsOnly = false { didSet { whole = false } }
    var ownLanguage = false { didSet { whole = false } }
    var whole = false
    var revealed = false
    /// Nil while they are on their way.
    private(set) var reviews: LetterboxdReviews?
    private(set) var friends: [LetterboxdReview]?
    private var turn = 0
    private var looked = false

    init(_ site: Letterboxd, imdb: String, member: String?) { self.site = site; self.imdb = imdb; self.member = member }

    func isFor(_ imdb: String, _ member: String?) -> Bool { self.imdb == imdb && self.member == member }

    /// Nothing is asked for until the section is on screen: the reviews are several pages of letterboxd.com.
    func look() {
        guard !looked else { return }
        looked = true
        Task { await read() }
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
}

extension TitleModel {
    /// The film on Letterboxd, and its place on PublicMetaDB's list, for a profile connected to them.
    func trackSites(_ model: AppModel) async {
        guard let m = meta, let p = model.active, !p.kid else { return }
        let sites = model.extras.sites, imdb = [trackedIds?.imdb, m.imdbId, m.id].compactMap { $0 }.first { $0.hasPrefix("tt") }
        if sites.letterboxdOn, ref.isMovie, !isAnime, let imdb {
            let member = sites.choice.username.isEmpty ? nil : sites.choice.username
            if letterboxd?.isFor(imdb, member) != true { withAnimation(Motion.quick) { letterboxd = LetterboxdModel(sites.letterboxd, imdb: imdb, member: member) } }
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
