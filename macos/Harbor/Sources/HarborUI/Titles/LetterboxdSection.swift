import HarborKit
import SwiftUI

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
        Button(tr("All reviews")) { openLetterboxd(all) }.buttonStyle(PillButton())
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
                        ForEach(shown) { ReviewCard(review: $0, reader: reader, nav: nav, open: openLetterboxd).transition(.opacity) }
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
            if missed { Button(tr("View on Letterboxd")) { openLetterboxd(Letterboxd.page(imdb: film.imdb) + "reviews/") }.buttonStyle(PillButton()) }
        }
    }
}

@MainActor private func heading(_ words: String) -> some View {
    Text(words).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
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
                Button(tr("Open on Letterboxd")) { openLetterboxd(film.film?.page ?? Letterboxd.page(imdb: film.imdb)) }.buttonStyle(PillButton())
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
                    Button { if let p = review.authorPage { openLetterboxd(p) } } label: { Text(verbatim: review.author.isEmpty ? tr("Anonymous") : review.author).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1) }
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
