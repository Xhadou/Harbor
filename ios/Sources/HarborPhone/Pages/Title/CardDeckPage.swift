import HarborKit
import SwiftUI

/// A row's titles as cards over the page: swiped sideways for the next, drawn up into the full view, pulled down to close.
/// A card grows out of the poster it was opened from and goes back into the one of the title it then shows.
struct CardDeckPage: View {
    let deck: CardDeck
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var way = Way.shared
    @State private var at: String?
    /// 0: in the poster. 1: a card.
    @State private var grown: CGFloat = 0
    /// The picture it grows out of, or goes into.
    @State private var origin: CardOrigin?
    /// How far the middle card is pulled down.
    @State private var pulled: CGFloat = 0
    /// The middle card is on its way to the full view, or there.
    @State private var out = false

    private static let side: CGFloat = 24, gap: CGFloat = 10

    var body: some View {
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            GeometryReader { g in
                let screen = g.size, latest = way.deckSource?.titles() ?? deck.titles
                let card = CGRect(x: Self.side, y: insets.top + 6, width: screen.width - Self.side * 2, height: screen.height - insets.top - 6 - max(insets.bottom - 14, 10))
                ScrollView(.horizontal) {
                    LazyHStack(spacing: Self.gap) {
                        ForEach(deck.titles) { t in one(t, card: card, screen: screen, insets: insets) }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, Self.side, for: .scrollContent).scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $at, anchor: .center).scrollIndicators(.hidden).scrollClipDisabled().scrollDisabled(out)
                .modifier(CardGrows(grown: reduceMotion ? 1 : grown, card: card, origin: origin, cover: cover))
                .opacity(reduceMotion ? grown : 1)
                // The one in the middle may have left the row; the one in its place is the middle then.
                .onChange(of: latest.map(\.id)) { way.deck?.takes(latest); if let shown = way.deck?.shown, shown != at { at = shown } }
            }
            .ignoresSafeArea()
        }
        // Behind the cards and to the screen's very edges; it thins as they go.
        .background { Color.black.opacity(0.86 * Double(grown) * (1 - Double(min(1, pulled / 300)))).ignoresSafeArea().onTapGesture { close() }.accessibilityHidden(true) }
        .onAppear {
            at = deck.shown
            // Back from a page that was opened from the full view, it is simply there.
            guard !deck.full else { grown = 1; out = true; return }
            origin = find(deck.shown)
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { grown = 1 }
        }
        .onChange(of: at) { was, now in
            guard let now, let i = way.deck?.titles.firstIndex(where: { $0.id == now }) else { return }
            way.deck?.index = i
            if was != nil, was != now { way.deck?.full = false; out = false; pulled = 0 }
            if i >= (way.deck?.titles.count ?? 0) - 3 { way.deckSource?.goesOn?() }
        }
        .sensoryFeedback(.selection, trigger: at) { old, new in old != nil && old != new }
        .accessibilityAddTraits(.isModal).accessibilityAction(.escape) { close() }
    }

    private func one(_ t: TitleRef, card: CGRect, screen: CGSize, insets: EdgeInsets) -> some View {
        let middle = t.id == (at ?? deck.shown)
        return DeckCard(title: t, middle: middle, card: card, screen: screen, insets: insets, full: middle && way.deck?.full == true, pulled: $pulled, out: $out, close: close)
            .frame(width: card.width, height: screen.height)
            .zIndex(middle ? 1 : 0).allowsHitTesting(middle)
            .accessibilityAction(named: tr("Next title")) { step(1) }
            .accessibilityAction(named: tr("Previous title")) { step(-1) }
    }

    /// The picture of this title in the row, where it is on the screen.
    private func find(_ id: String) -> CardOrigin? {
        guard let o = way.posters["\(deck.row)|\(id)"], let window = System.window?.bounds, window.intersects(o.frame) else { return nil }
        return o
    }

    /// That picture again, asked for as the row asks for it: a second drawing of the same file, so nothing changes when the cards go.
    private var cover: Art? {
        guard let origin, !origin.hero, let t = deck.titles.first(where: { $0.id == (at ?? deck.shown) }) else { return nil }
        if origin.wide { return Art(url: Portraits.shared.wide(t, app.browse), or: t.backdrop, side: origin.frame.width, without: t.name) }
        return Art(url: (app.browse?.localArt?.known[t.id] ?? nil) ?? t.poster, or: t.poster, side: origin.frame.height, without: t.name)
    }

    private func step(_ by: Int) {
        guard let i = deck.titles.firstIndex(where: { $0.id == at }), deck.titles.indices.contains(i + by) else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { at = deck.titles[i + by].id }
    }

    private func close() {
        origin = find(at ?? deck.shown)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { grown = 0; pulled = 0 } completion: { way.deck = nil }
    }
}

/// The cards growing out of a picture: all of them shrunk to it and cut to its shape, the picture over them while they are small.
/// Without one to go by they come up from below.
private struct CardGrows: ViewModifier, @MainActor Animatable {
    var grown: CGFloat
    let card: CGRect
    let origin: CardOrigin?
    let cover: Art?

    var animatableData: CGFloat {
        get { grown }
        set { grown = newValue }
    }

    private func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * grown }

    func body(content: Content) -> some View {
        let from = origin?.frame ?? card.offsetBy(dx: 0, dy: card.height * 1.1)
        let window = CGRect(x: between(from.minX, card.minX), y: between(from.minY, card.minY), width: between(from.width, card.width), height: between(from.height, card.height))
        let scale = window.width / card.width, settled = grown >= 1
        let corners = origin?.corners ?? (Theme.poster, Theme.poster), top = between(corners.0, 30), bottom = between(corners.1, 30)
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
        content
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: window.minX - card.minX * scale, y: window.minY - card.minY * scale)
            // The big picture has words and buttons of its own, which the fading cards leave to be seen.
            .opacity(origin?.hero == true ? Double(CardLift.faded(grown: grown)) : 1)
            // Once there, the middle card may widen to the whole screen: nothing is cut then.
            .mask(alignment: .topLeading) {
                if settled { Rectangle() } else {
                    shape.frame(width: window.width, height: max(0, window.height)).offset(x: window.minX, y: window.minY)
                }
            }
            .overlay(alignment: .topLeading) {
                if let cover, !settled {
                    cover.frame(width: window.width, height: max(0, window.height)).clipShape(shape)
                        .offset(x: window.minX, y: window.minY).opacity(Double(CardLift.cover(grown: grown))).allowsHitTesting(false)
                }
            }
    }
}

/// Where a drag over a card comes to rest.
private struct CardRests: ScrollTargetBehavior {
    let began: CGFloat
    let rise: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = CardLift.rest(aim: target.rect.minY, began: began, rise: rise)
    }
}

/// One title as a card: its picture, and a panel over its foot that is drawn up over it. Drawn up, the card is the whole screen.
private struct DeckCard: View {
    let title: TitleRef
    let middle: Bool
    let card: CGRect
    let screen: CGSize
    let insets: EdgeInsets
    let full: Bool
    @Binding var pulled: CGFloat
    @Binding var out: Bool
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    @State private var desk: TitleDesk?
    @State private var place = UUID()
    @State private var opens = false
    @State private var sheet: TitleSheet?
    @State private var scroll = ScrollPosition(edge: .top)
    /// How far it is scrolled.
    @State private var lift: CGFloat = 0
    /// Where the last drag began.
    @State private var began: CGFloat = 0
    @State private var held = false

    private var failed: Bool { desk?.title.failed == true && desk?.title.meta == nil }
    private var spot: TrailerStage.Spot { .init(place: place, title: title.id) }
    private var ref: TitleRef { desk?.title.ref ?? title }
    private var kid: Bool { app.active?.kid == true }
    /// Very large words get more of the card.
    private var art: CGFloat { (card.height * (size.isAccessibilitySize ? 0.3 : 0.5)).rounded() }
    /// The panel stops below the two buttons at the top.
    private var head: CGFloat { insets.top + 58 }
    private var rise: CGFloat { max(1, card.minY + art - head) }
    private var far: CGFloat { min(1, max(0, lift / rise)) }

    var body: some View {
        let p = far, down = max(0, -lift)
        let width = card.width + (screen.width - card.width) * p
        // What the card covers now: its place in the row of cards, widening to the screen.
        let top = card.minY * (1 - p) + down, bottom = card.maxY + (screen.height - card.maxY) * p + down
        let shape = UnevenRoundedRectangle(topLeadingRadius: 30 * (1 - p), bottomLeadingRadius: 30 * (1 - p), bottomTrailingRadius: 30 * (1 - p), topTrailingRadius: 30 * (1 - p))
        ZStack(alignment: .top) {
            shape.fill(Theme.surface).frame(width: width, height: max(0, bottom - top)).offset(y: top)
            picture(width: width, dim: p).offset(y: top)
            ScrollView {
                VStack(spacing: 0) {
                    // The picture shows through here, and what is pressed on it lies on the panel's edge.
                    Color.clear.frame(height: card.minY + art).contentShape(.rect)
                        .overlay(alignment: .bottom) { sounds.frame(width: card.width).opacity(Double(1 - p * 2)) }
                    panel(width: width)
                        .frame(minHeight: screen.height - head, alignment: .top)
                        .background(Theme.surface, in: .rect(topLeadingRadius: 22 * p, topTrailingRadius: 22 * p))
                }
                .frame(maxWidth: .infinity)
            }
            .scrollPosition($scroll)
            .scrollTargetBehavior(CardRests(began: began, rise: rise))
            .scrollBounceBehavior(.always).scrollIndicators(.hidden)
            .frame(width: screen.width, height: screen.height)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                lift = y
                guard middle else { return }
                pulled = max(0, -y)
                if (y > 2) != out { out = y > 2 }
            }
            .onScrollPhaseChange { was, phase, context in
                let y = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                if phase == .interacting { began = max(0, y); held = true }
                // Let go of far enough below its place, or thrown there.
                if held, phase != .interacting, CardLift.closes(pull: -y, began: began) { held = false; close() }
                if phase == .idle { held = false; if middle { Way.shared.deck?.full = y >= rise - 2 } }
            }
            // The card's own shape: a press beside it isn't a press on it.
            .mask(alignment: .top) { shape.frame(width: width, height: max(0, bottom - top)).offset(y: top) }
            play.padding(.horizontal, Theme.inset).padding(.top, 10).padding(.bottom, 14 + max(0, insets.bottom - 14) * p)
                .frame(width: width)
                .background(LinearGradient(colors: [Theme.surface.opacity(0), Theme.surface], startPoint: .top, endPoint: .init(x: 0.5, y: 0.25)))
                .clipShape(.rect(bottomLeadingRadius: 30 * (1 - p), bottomTrailingRadius: 30 * (1 - p)))
                .frame(height: screen.height, alignment: .bottom).offset(y: bottom - screen.height)
            // Scrolled on past the full view, the words go under the buttons.
            Theme.surface.frame(width: screen.width, height: head).mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .opacity(Double(min(1, max(0, (lift - rise) / 30)))).allowsHitTesting(false)
            bar(p).frame(width: width).offset(y: top + insets.top * p)
        }
        .frame(width: card.width, height: screen.height, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sheet(item: $sheet) { s in if let desk { TitleSheetPage(sheet: s, desk: desk).environment(app).says(app) } }
        .modifier(AnimeSeasons(desk: desk))
        .onAppear { if full { scroll.scrollTo(y: rise) } }
        // A card that is swiped away is a card again when it is come back to.
        .onChange(of: middle) { _, on in if !on { scroll.scrollTo(y: 0) } }
        .sensoryFeedback(.impact(weight: .light), trigger: far >= 1) { _, on in on }
        .onChange(of: app.playback == nil) { _, closed in if closed, middle { desk?.filmOver(app, seen: true) } }
        .task(id: middle) {
            // Cards that are only passed ask for nothing.
            guard middle, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            await Portraits.shared.look(for: title, app.browse)
            if desk == nil { desk = TitleDesk(title) }
            desk?.open(app)
        }
        .onChange(of: Reach.shared.on) { _, on in if on, middle, failed { desk?.retry(app) } }
        .playsTrailer(middle ? title : nil, in: middle ? spot : nil, after: .seconds(1), rests: middle && sheet == nil && p < 1, card: true) { await desk?.trailerIds(app) ?? [] }
    }

    private func picture(width: CGFloat, dim: CGFloat) -> some View {
        let shown = Portraits.shared.picture(title, app.browse), tall = art + card.minY * far
        return Art(url: shown?.url ?? ref.backdrop, or: ref.backdrop, side: card.height * 0.9, without: ref.name)
            .frame(width: width, height: tall).clipped()
            .overlay { if middle { TrailerBehind(spot: spot) } }
            .overlay { Color.black.opacity(0.6 * Double(dim)) }
            .clipShape(.rect(topLeadingRadius: 30 * (1 - dim), topTrailingRadius: 30 * (1 - dim)))
            .allowsHitTesting(false)
    }

    /// What is on the panel. Its words are as wide as the card is.
    private func panel(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().fill(Theme.inkSubtle).frame(width: 38, height: 4).frame(maxWidth: .infinity).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: ref.name).font(.title2.bold()).foregroundStyle(Theme.ink).lineLimit(2)
                Text(verbatim: desk?.facts(kid: false) ?? TitleLine.words(kind: title.isMovie ? tr("Movie") : tr("TV show"), genres: title.genres.map(GenreNames.shown), year: title.releaseInfo, length: nil, rated: nil, seen: nil))
                    .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2).contentTransition(.opacity)
            }
            .padding(.horizontal, Theme.inset)
            if let desk { TitleButtons(desk: desk, trailer: false) } else { TitleButtons.room }
            if middle, let desk, !failed {
                VStack(alignment: .leading, spacing: Theme.rows) { TitleBody(desk: desk, sheet: $sheet) }
                    .environment(\.pageWidth, width)
            } else {
                Text(verbatim: title.description ?? "").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(6).padding(.horizontal, Theme.inset)
            }
        }
        .padding(.top, 8).padding(.bottom, 110)
        .frame(width: width, alignment: .top)
        .accessibilityAction(named: tr("View details")) { withAnimation(Motion.open) { scroll.scrollTo(y: rise) } }
    }

    private func bar(_ p: CGFloat) -> some View {
        HStack {
            // Opened out, it goes back to the card the way it came; on the card, it closes.
            RoundButton("chevron.down", tr("Close")) {
                if lift > 2 { Way.shared.deck?.full = false; withAnimation(Motion.pick(Motion.open, reduce: System.reducesMotion)) { scroll.scrollTo(y: 0) } } else { close() }
            }
            Spacer()
            ShareLink(item: SharedTitle(type: ref.type, id: desk?.title.meta?.id ?? ref.id).address) { round("square.and.arrow.up") }
                .foregroundStyle(.white).accessibilityLabel(tr("Share"))
            if p >= 1, let desk, !kid, !failed { TitleMore(desk: desk).labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 44, height: 44).background(.black.opacity(0.45), in: .circle).foregroundStyle(.white).transition(.opacity) }
        }
        .padding(12)
    }

    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44).background(.black.opacity(0.45), in: .circle)
    }

    private var sounds: some View {
        HStack(alignment: .bottom) {
            TrailerSign(spot: middle ? spot : nil)
            Spacer()
            if let desk, desk.trailers?.isEmpty != true {
                Button {
                    guard !opens else { return }
                    opens = true
                    Task {
                        await TrailerPlayer.shared.press(desk.title.ref, on: desk.title.asked, from: nil, app) { await desk.pressTrailer(app) }
                        opens = false
                    }
                } label: {
                    Label(tr("Full trailer"), systemImage: "play.fill").font(.footnote.weight(.semibold)).padding(.horizontal, 14).frame(height: 38)
                        .background(.black.opacity(0.5), in: .capsule)
                }
                .buttonStyle(.sinks).foregroundStyle(.white).transition(.opacity)
            }
        }
        .padding(12)
    }

    @ViewBuilder private var play: some View {
        // A show whose details couldn't be had has no episode to play: it is asked for again.
        if !title.isMovie, let desk, failed { MainButton(tr("Try again"), symbol: "arrow.clockwise") { desk.retry(app) } } else {
            let act = desk?.act(app) ?? MainAct(film: title.isMovie, episode: nil, begun: false)
            MainButton(act.words, symbol: act.symbol, busy: desk?.title.meta == nil && !title.isMovie) { desk?.play(app) }
                .contextMenu { Button(tr("Sources"), systemImage: "list.bullet") { desk?.play(app, list: true) } }
        }
    }
}
