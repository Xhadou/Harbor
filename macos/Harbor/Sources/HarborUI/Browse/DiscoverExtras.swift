import AppKit
import HarborKit
import Observation
import SwiftUI

/// A list's row: its first titles with their places, and the way to all of it (curated-list-row.tsx).
struct CuratedRow: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let list: CuratedList
    let sizes: CardSizes

    static func id(_ list: CuratedList) -> String { "list-\(list.id)" }

    var body: some View {
        TitleRow(model: model, session: session, nav: nav, row: Self.id(list), title: list.shownTitle, kicker: Words.current.text(list.curator), items: list.head.map { TitleRef(list.meta($0)) }, sizes: sizes,
                 badges: list.badges(list.head), all: { model.open(.curated(list.id)) })
            .equatable()
    }
}

/// The way into the queue: its first titles side by side, dimmed (discovery-queue-cta.tsx).
struct QueueBanner: View {
    let model: AppModel
    let nav: CardNav
    let queue: QueueModel
    let width: CGFloat

    static let row = "extra-queue"
    static func height(_ width: CGFloat) -> CGFloat { min(max((width * 0.17).rounded(), 150), 240) }

    var body: some View {
        let height = Self.height(width), wide = width - Theme.pageInset * 2
        let shown = Array(queue.items.prefix(6)), part = wide / 6
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Your Discovery Queue"), kicker: queue.items.isEmpty ? nil : tr("{count} picks ready", ["count": queue.items.count]))
            CardButton(id: CardID(row: Self.row, item: "open"), nav: nav, press: { rect in
                model.open(.queue, from: rect.map { PageOrigin(rect: $0, art: shown.first?.meta.background, aspect: height / wide) })
            }) { lit in
                ZStack {
                    Theme.elevated
                    HStack(spacing: 0) {
                        ForEach(shown) { i in CardPicture(i.meta.background ?? i.meta.poster, width: part, height: height).frame(width: part, height: height).clipped() }
                    }
                    .frame(width: wide, alignment: .leading)
                    .opacity(lit ? 0.62 : 0.46)
                    RadialGradient(colors: [Theme.canvas.opacity(0.72), .clear], center: .center, startRadius: 0, endRadius: wide * 0.34)
                    HStack(spacing: 14) {
                        Text(tr("Explore")).font(.system(size: 34, weight: .bold))
                        Image(systemName: "arrow.forward").font(.system(size: 26, weight: .semibold)).offset(x: lit ? 5 : 0)
                    }
                    .foregroundStyle(Theme.ink)
                }
                .frame(width: wide, height: height)
                .clipShape(.rect(cornerRadius: Theme.panelRadius))
                .lift(lit, width: wide)
                .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }
}

/// The day's film and what is said of it (critics-pick.tsx).
struct CriticsPickRow: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let extras: DiscoverModel
    let width: CGFloat
    @State private var pointer = NamePointer()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.layoutDirection) private var direction

    static let row = "extra-critics"
    static let height: CGFloat = 484
    private var pick: TitleRef? { extras.pick.flatMap { $0 } }

    @MainActor static func items(_ extras: DiscoverModel) -> [String] { ["open"] + (extras.words?.named.indices.map(CriticReview.item) ?? []) + (extras.facts?.stills.prefix(4).indices.map { "s\($0)" } ?? []) + (extras.facts?.cast.prefix(12).map { "p\($0.id)" } ?? []) + ["play"] }

    var body: some View {
        let wide = width - Theme.pageInset * 2, side = min(max(wide * 0.34, 260), 400), art = wide - side - 16
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Critics' Pick"), kicker: tr("Loved by reviewers today"))
            HStack(spacing: 16) {
                if let t = pick {
                    picture(t, art)
                    words(t, side)
                } else {
                    RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.elevated.opacity(0.55)).frame(width: art)
                    RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.elevated.opacity(0.35)).frame(width: side)
                }
            }
            .frame(height: Self.height)
            .overlay(alignment: .topLeading) {
                if let s = pointer.shown, let p = extras.facts?.people.first(where: { $0.id == s.person }) {
                    PersonPeek(session: session, person: p)
                        .onHover { if $0 { pointer.stay() } else { pointer.point(nil) } }
                        .offset(x: min(max((direction == .rightToLeft ? wide - s.rect.maxX : s.rect.minX) - 8, 0), max(wide - PersonPeek.width, 0)), y: s.rect.maxY + 10)
                        .transition(still ? .opacity : .opacity.combined(with: .offset(y: -8)))
                        .id("\(s.at)|\(s.person)")
                }
            }
            .coordinateSpace(.named(CriticReview.space))
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private var critics: [TitleScore] {
        [model.flag("showRtBadge") ? extras.ratings?.rtCritics.map { TitleScore(.rt, "\($0)%", number: Double($0)) } : nil,
         extras.ratings?.metacritic.map { TitleScore(.metacritic, "\($0)", number: Double($0)) }].compactMap { $0 }
    }

    private func readAll(_ t: TitleRef, _ f: CriticFacts) { model.desk.ask { close in WholeReview(model: model, title: t, facts: f, at: extras.review, close: close) } }

    private func stills(_ t: TitleRef, _ f: CriticFacts, _ width: CGFloat) -> some View {
        let gap: CGFloat = 8, wide = ((width - 44 - gap * 3) / 4).rounded(.down), tall = (wide * 9 / 16).rounded()
        return HStack(spacing: gap) {
            ForEach(Array(f.stills.prefix(4).enumerated()), id: \.element) { i, still in
                CardButton(id: CardID(row: Self.row, item: "s\(i)"), nav: nav, press: { _ in
                    model.desk.ask { close in PictureViewer(model: model, title: t.name, pictures: f.stills, at: i, close: close) }
                }) { lit in
                    CardPicture(still, width: wide, height: tall).frame(width: wide, height: tall).background(Theme.elevated).clipShape(.rect(cornerRadius: 8)).lift(lit, width: 120)
                }
                .accessibilityLabel(tr("{title} image viewer", ["title": t.name]))
            }
        }
    }

    private func picture(_ t: TitleRef, _ width: CGFloat) -> some View {
        CardButton(id: CardID(row: Self.row, item: "open"), nav: nav, press: { rect in
            model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.background, aspect: Self.height / width) })
        }) { lit in
            ZStack(alignment: .bottomLeading) {
                CardPicture(t.background.map { $0.replacingOccurrences(of: "/t/p/w780/", with: "/t/p/w1280/") }, width: width, height: Self.height).frame(width: width, height: Self.height)
                LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .black.opacity(0.3), location: 0.4), .init(color: .clear, location: 0.7)], startPoint: .bottom, endPoint: .top)
                VStack(alignment: .leading, spacing: 10) {
                    TitlePlate(title: t, logoHeight: 76, logoWidth: min(300, width * 0.6), fontSize: 32)
                    HStack(spacing: 12) {
                        Text([t.releaseInfo, t.imdbRating.map { t.id.hasPrefix("tt") ? "IMDb \($0)" : "★ \($0)" }].compactMap { $0 }.joined(separator: " · "))
                        ForEach(critics) { s in HStack(spacing: 5) { ScoreMark(source: s.source, score: s, height: 15); Text(verbatim: s.text) }.transition(.opacity) }
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.8))
                }
                .padding(24)
            }
            .frame(width: width, height: Self.height)
            .background(Theme.elevated)
            .clipShape(.rect(cornerRadius: Theme.panelRadius))
            .lift(lit, width: width)
        }
        .panelMenu { TitleMenu(model: model, session: session, title: t) }
    }

    private func words(_ t: TitleRef, _ width: CGFloat) -> some View {
        let f = extras.facts, reviews = f?.reviews ?? [], at = extras.review, review = reviews.indices.contains(at) ? reviews[at] : nil
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                CriticReview(model: model, nav: nav, words: extras.words ?? CriticWords(t.description ?? tr("A standout this week."), people: []), people: f?.people ?? [], pointer: pointer)
                if let r = review {
                    HStack(spacing: 6) {
                        Text(verbatim: r.author).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        if let n = r.rating { Text(verbatim: "· \(n.formatted(.number.precision(.fractionLength(0...1))))/10") }
                        if let url = r.url.flatMap(URL.init(string:)), url.scheme == "https" {
                            Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.forward.square").contentShape(Rectangle()) }
                                .buttonStyle(.plain).help(tr("Open review source")).accessibilityLabel(tr("Open review source"))
                        }
                        Spacer(minLength: 4)
                        if let f { full(t, f) }
                    }
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.top, 12)
                } else if let f, f.overview != nil { full(t, f).font(Typeface.small).padding(.top, 12) }
            }
            .id(at)
            .transition(.opacity)
            Spacer(minLength: 12)
            if let f, !f.stills.isEmpty { stills(t, f, width).padding(.bottom, 14).transition(.opacity) }
            if let f, !f.cast.isEmpty { faces(f, width).transition(.opacity) }
            if let d = f?.director {
                HStack {
                    Text(tr("Director")).foregroundStyle(Theme.inkSubtle)
                    Spacer()
                    Button(d.name) { model.open(.person(PersonRef(number: d.id, name: d.name, photo: d.photo)), from: nil) }.buttonStyle(.plain).foregroundStyle(Theme.ink)
                }
                .font(Typeface.body).lineLimit(1).padding(.top, 14)
            }
            HStack(spacing: 8) {
                if reviews.count > 1 {
                    Button { turn(-1) } label: { Image(systemName: "chevron.backward") }.accessibilityLabel(tr("Previous review"))
                    Button { turn(1) } label: { Image(systemName: "chevron.forward") }.accessibilityLabel(tr("Next review"))
                    Text(verbatim: "\(at + 1)/\(reviews.count)").font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                }
                Spacer(minLength: 0)
                ArtAction(id: CardID(row: Self.row, item: "play"), nav: nav, primary: true, title: tr("Play"), symbol: "play.fill") { model.playTitle(t) }
            }
            .buttonStyle(PillButton())
            .padding(.top, 18)
        }
        .padding(22)
        .frame(width: width, height: Self.height)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
    }

    private func faces(_ f: CriticFacts, _ width: CGFloat) -> some View {
        let size: CGFloat = 52
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Cast")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            HStack(spacing: 10) {
                ForEach(f.cast.prefix(max(3, Int((width - 44 + 10) / (size + 10)))), id: \.id) { p in
                    CardButton(id: CardID(row: Self.row, item: "p\(p.id)"), nav: nav, press: { rect in
                        model.open(.person(PersonRef(number: p.id, name: p.name, photo: p.photo, note: p.part)), from: rect.map { PageOrigin(rect: $0, art: p.photo, aspect: 1, round: true) })
                    }) { lit in
                        PersonPicture(name: p.name, photo: p.photo, width: size, height: size).clipShape(.circle).lift(lit, width: 150)
                    }
                    .help([p.name, p.part].compactMap { $0 }.joined(separator: " · "))
                }
            }
        }
    }

    private func full(_ t: TitleRef, _ f: CriticFacts) -> some View {
        Button(tr("Read full")) { readAll(t, f) }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Theme.ink)
    }

    private func turn(_ by: Int) { withAnimation(Motion.quick) { extras.turn(by) } }
}
