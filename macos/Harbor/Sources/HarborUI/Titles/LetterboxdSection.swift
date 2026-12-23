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

struct LetterboxdSection: View {
    let model: AppModel
    @Bindable var film: LetterboxdModel
    @State var reader: CommentReader
    let nav: CardNav

    var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            if film.member != nil { LetterboxdPanel(model: model, film: film, nav: nav) }
            VStack(alignment: .leading, spacing: 18) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { heading(tr("Letterboxd Reviews")); Spacer(minLength: 16); tools.fixedSize() }
                    VStack(alignment: .leading, spacing: 12) { heading(tr("Letterboxd Reviews")); FlowLine(spacing: 8) { choices } }
                }
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.pageInset)
        .onScrollVisibilityChange(threshold: 0.01) { if $0 { film.look() } }
    }

    private var tools: some View { HStack(spacing: 8) { choices } }

    @ViewBuilder private var choices: some View {
        if film.member != nil {
            PillPicker(counted: [(false, tr("All"), film.reviews?.list.count), (true, tr("Friends"), film.friends?.count)], value: $film.friendsOnly)
        }
        if !film.friendsOnly { SortMenu(options: LetterboxdReviews.Sort.allCases.map { ($0, Self.name($0)) }, value: $film.sort).transition(.opacity) }
        if model.language != "en" {
            Button(tr("In {language}", ["language": language])) { withAnimation(Motion.quick) { film.ownLanguage.toggle() } }.buttonStyle(PillButton(on: film.ownLanguage)).accessibilityAddTraits(film.ownLanguage ? .isSelected : [])
        }
        Button { Task { await film.read() } } label: { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)) }
            .buttonStyle(PillButton()).disabled(film.reviews == nil).help(tr("Refresh")).accessibilityLabel(tr("Refresh"))
        Button(tr("All reviews")) { open(all) }.buttonStyle(PillButton())
    }

    private static func name(_ s: LetterboxdReviews.Sort) -> String {
        switch s { case .popular: tr("Most liked"); case .newest: tr("Most recent"); case .highest: tr("Highest rated"); case .lowest: tr("Lowest rated"); case .longest: tr("Longest") }
    }

    private var language: String { Words.languages.first { $0.code == model.language }?.nativeLabel ?? model.language }
    private var all: String { film.reviews?.list.first?.page ?? Letterboxd.page(imdb: film.imdb) + "reviews/" }

    @ViewBuilder private var content: some View {
        if let got = film.reviews, !film.friendsOnly || film.friends != nil {
            let listed = film.listed(model.language), shown = film.shown(model.language), veiled = model.flag("blurComments") && !film.revealed
            if got.unsorted, !film.friendsOnly {
                Text(got.partial ? tr("Some recent reviews couldn't be loaded, so fallback reviews are shown after the newest results.") : tr("Letterboxd didn't share review dates right now, so these are shown by popularity."))
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            }
            if listed.isEmpty { none(got) } else {
                CommentVeil(on: veiled, row: LetterboxdModel.row, button: tr("Reveal reviews"), note: tr("Reviews are hidden"), after: shown.first?.id, nav: nav, reveal: { film.revealed = true }) {
                    VStack(alignment: .leading, spacing: 12) {
                        TranslateBar(reader: reader, texts: shown.map(\.text)).frame(maxWidth: .infinity, alignment: .trailing)
                        ForEach(shown) { ReviewCard(review: $0, reader: reader, nav: nav, open: open).transition(.opacity) }
                        if listed.count > shown.count {
                            MoreLine(title: tr("Show {n} more reviews", ["n": listed.count - shown.count]), row: LetterboxdModel.row, busy: false, nav: nav) {
                                nav.set(CardID(row: LetterboxdModel.row, item: listed[shown.count].id))
                                withAnimation(Motion.open) { film.whole = true }
                            }
                        }
                    }
                }
            }
        } else { CommentGhosts().transition(.opacity) }
    }

    private func none(_ got: LetterboxdReviews) -> some View {
        let missed = got.list.isEmpty && !film.friendsOnly && !film.ownLanguage
        return HStack(spacing: 14) {
            Quiet(film.ownLanguage ? tr("No reviews in {language} here.", ["language": language]) : film.friendsOnly ? tr("No reviews from your friends for this film.") : tr("Reviews couldn't be loaded right now."))
            if missed { Button(tr("View on Letterboxd")) { open(Letterboxd.page(imdb: film.imdb) + "reviews/") }.buttonStyle(PillButton()) }
        }
    }
}

@MainActor private func heading(_ words: String) -> some View {
    Text(words).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
}

@MainActor private func open(_ page: String) {
    if let u = URL(string: page), u.scheme == "https", u.host() == "letterboxd.com" || u.host()?.hasSuffix(".letterboxd.com") == true || u.host() == "boxd.it" { NSWorkspace.shared.open(u) }
}

/// The viewer's own rating and marks there.
private struct LetterboxdPanel: View {
    let model: AppModel
    let film: LetterboxdModel
    let nav: CardNav

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                heading("Letterboxd")
                Spacer(minLength: 16)
                Button(tr("Open on Letterboxd")) { open(film.film?.page ?? Letterboxd.page(imdb: film.imdb)) }.buttonStyle(PillButton())
            }
            Group {
                if let f = film.film { standing(f).transition(.opacity) } else if film.filmMissed { Quiet(tr("Letterboxd unavailable right now.")) } else {
                    HStack(spacing: 10) { ForEach([150, 110, 120], id: \.self) { Capsule().fill(Theme.elevated).frame(width: $0, height: 30) } }.accessibilityHidden(true).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(16).background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        }
    }

    private func standing(_ f: LetterboxdFilm) -> some View {
        FlowLine(spacing: 14) {
            HStack(spacing: 10) {
                Text(tr("Your rating")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                Stars(value: Int(((f.mine ?? 0) * 2).rounded()), pick: f.rate == nil ? nil : { n in film.rate(Double(n) / 2 == f.mine ? nil : n, model) })
                if f.mine != nil, f.rate != nil { Button(tr("Remove rating")) { film.rate(nil, model) }.buttonStyle(.plain).font(Typeface.small).foregroundStyle(Theme.inkSubtle).transition(.opacity) }
            }
            .frame(height: 30)
            HStack(spacing: 8) {
                if f.watch != nil { mark("watched", .watched, f.watched, f.watched ? tr("Watched") : tr("Mark watched"), "eye") }
                if f.like != nil { mark("liked", .liked, f.liked, f.liked ? tr("Liked") : tr("Like"), "heart") }
                if f.save != nil { mark("watchlist", .watchlist, f.inWatchlist, f.inWatchlist ? tr("In Watchlist") : tr("Watchlist"), "bookmark") }
            }
            if let r = f.rating {
                Text(tr("Avg ★ {rating}", ["rating": r.formatted(.number.precision(.fractionLength(1)))])).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkMuted).frame(height: 30)
            }
        }
        .disabled(film.changing)
    }

    private func mark(_ item: String, _ m: Letterboxd.Mark, _ on: Bool, _ words: String, _ symbol: String) -> some View {
        let press = { film.set(m, !on, model) }
        return Button(action: press) { Label(words, systemImage: on ? symbol + ".fill" : symbol).labelStyle(TightLabel()).contentTransition(.opacity) }
            .buttonStyle(PillButton(on: on, lit: nav.lit(CardID(row: LetterboxdModel.panel, item: item)).on))
            .accessibilityAddTraits(on ? .isSelected : [])
            .stop(item, row: LetterboxdModel.panel, nav, press: press)
    }
}

private struct ReviewCard: View {
    let review: LetterboxdReview
    let reader: CommentReader
    let nav: CardNav
    let open: (String) -> Void

    var body: some View {
        let lit = nav.lit(CardID(row: LetterboxdModel.row, item: review.id)).on, text = review.text
        HStack(alignment: .top, spacing: 12) {
            CommentFace(name: review.author, picture: review.avatar)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button { if let p = review.authorPage { open(p) } } label: { Text(verbatim: review.author.isEmpty ? tr("Anonymous") : review.author).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1) }
                        .buttonStyle(.plain).disabled(review.authorPage == nil)
                    if let d = review.date { Text(verbatim: Self.day(d)).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize() }
                    if let l = review.language, l != "en" { Text(verbatim: l.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.inkSubtle).fixedSize() }
                    Spacer(minLength: 8)
                    if let s = review.score { Stars(value: Int(s * 2), size: 11).fixedSize() }
                }
                Text(verbatim: reader.text(text) ?? text).font(.system(size: 13.5)).foregroundStyle(Theme.ink.opacity(0.9)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Button { reader.toggle(text) } label: {
                    HStack(spacing: 4) {
                        if reader.isBusy(text) { ProgressView().controlSize(.mini) } else { Image(systemName: "translate").imageScale(.small) }
                        Text(reader.isShown(text) ? tr("Show original") : reader.isMissed(text) ? tr("Couldn't translate. Try again") : tr("Translate"))
                    }
                }
                .buttonStyle(.plain).font(Typeface.small).foregroundStyle(Theme.inkMuted).disabled(reader.isBusy(text))
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(lit ? Theme.elevated : Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        .animation(Motion.quick, value: lit)
        .stop(review.id, row: LetterboxdModel.row, nav) { reader.toggle(text) }
    }

    private static func day(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language), timeZone: .gmt))
    }
}
