import HarborKit
import SwiftUI

/// A row's titles as cards over the page: swiped sideways for the next, pulled up for the whole page, down to close.
struct CardDeckPage: View {
    let deck: CardDeck
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var way = Way.shared
    @State private var at: String?
    @State private var drag: CGFloat = 0
    /// A finger is drawing the cards up or down. A sideways swipe taking over ends that without a word.
    @GestureState private var held = false
    /// Pulled far enough for letting go to do something.
    @State private var armed = false
    /// On its way up into the full page.
    @State private var grows = false
    @State private var risen = false
    /// The page's height, as last measured.
    @State private var tall: CGFloat = 800

    private static let side: CGFloat = 24, gap: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            let width = g.size.width - Self.side * 2, height = g.size.height, latest = way.deckSource?.titles() ?? deck.titles
            ZStack {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: Self.gap) {
                        ForEach(deck.titles) { t in
                            DeckCard(title: t, middle: t.id == (at ?? deck.shown), width: width, height: height, close: close, open: { open(t, height: height) })
                                .frame(width: width, height: height)
                                .scaleEffect(grows && t.id == at ? g.size.width / width : 1)
                                .accessibilityAction(named: tr("Next title")) { step(1) }
                                .accessibilityAction(named: tr("Previous title")) { step(-1) }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, Self.side, for: .scrollContent).scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $at, anchor: .center).scrollIndicators(.hidden).scrollClipDisabled()
                .offset(y: drag + (risen || reduceMotion ? 0 : height * 0.4)).opacity(risen ? 1 : 0)
                .simultaneousGesture(pull(height))
            }
            // The one in the middle may have left the row; the one in its place is the middle then.
            .onChange(of: latest.map(\.id)) { way.deck?.takes(latest); if let shown = way.deck?.shown, shown != at { at = shown } }
            .onChange(of: height, initial: true) { tall = height }
        }
        .padding(.top, 6).padding(.bottom, 4)
        // Behind the cards and to the screen's very edges; it thins as they are drawn down.
        .background { Color.black.opacity(risen ? 0.86 * (1 - Double(min(1, max(0, drag) / (tall * 0.6)))) : 0).ignoresSafeArea().onTapGesture { close() }.accessibilityHidden(true) }
        .onAppear {
            at = deck.shown
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { risen = true }
        }
        .onChange(of: at) { was, now in
            guard let now, let i = way.deck?.titles.firstIndex(where: { $0.id == now }) else { return }
            way.deck?.index = i
            if i >= (way.deck?.titles.count ?? 0) - 3 { way.deckSource?.goesOn?() }
        }
        .onChange(of: held) { _, on in
            guard !on, risen, !grows, drag != 0 else { return }
            armed = false
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { drag = 0 }
        }
        .sensoryFeedback(.selection, trigger: at) { old, new in old != nil && old != new }
        .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, on in on }
        .accessibilityAddTraits(.isModal).accessibilityAction(.escape) { close() }
    }

    private func pull(_ height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($held) { _, on, _ in on = true }
            .onChanged { v in
                guard abs(v.translation.height) > abs(v.translation.width) else { return }
                drag = v.translation.height < 0 ? v.translation.height * 0.35 : v.translation.height
                armed = CardDrag.end(moved: v.translation, predicted: v.translation, height: height) != .stay
            }
            .onEnded { v in
                armed = false
                switch CardDrag.end(moved: v.translation, predicted: v.predictedEndTranslation, height: height) {
                case .open: if let t = way.deck.map({ $0.titles[$0.index] }) { open(t, height: height) }
                case .close: close()
                case .stay: withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { drag = 0 }
                }
            }
    }

    private func step(_ by: Int) {
        guard let i = deck.titles.firstIndex(where: { $0.id == at }), deck.titles.indices.contains(i + by) else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { at = deck.titles[i + by].id }
    }

    private func close() {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { risen = false; drag = 0 } completion: { way.deck = nil }
    }

    /// The card grows to the page's size, and the page is there in its place.
    private func open(_ t: TitleRef, height: CGFloat) {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { grows = !reduceMotion; drag = 0 } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { way.pullUp(t) }
            way.deck = nil
        }
    }
}

private struct DeckCard: View {
    let title: TitleRef
    let middle: Bool
    let width: CGFloat
    let height: CGFloat
    let close: () -> Void
    let open: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    @State private var desk: TitleDesk?
    @State private var place = UUID()
    @State private var opens = false

    private var failed: Bool { desk?.title.failed == true && desk?.title.meta == nil }
    private var spot: TrailerStage.Spot { .init(place: place, title: title.id) }
    private var ref: TitleRef { desk?.title.ref ?? title }

    var body: some View {
        // Very large words get more of the card, and stop growing where they still fit; the full page has them at their size.
        let art = (height * (size.isAccessibilitySize ? 0.3 : 0.5)).rounded(), picture = Portraits.shared.picture(title, app.browse)
        VStack(spacing: 0) {
            Art(url: picture?.url ?? ref.backdrop, or: ref.backdrop, side: height * 0.9, without: ref.name)
                .frame(width: width, height: art).clipped()
                .overlay { if middle { TrailerBehind(spot: spot) } }
                .overlay(alignment: .top) { top }
                .overlay(alignment: .bottom) { sounds }
            VStack(alignment: .leading, spacing: 10) {
                Capsule().fill(Theme.inkSubtle).frame(width: 38, height: 4).frame(maxWidth: .infinity).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: ref.name).font(.title2.bold()).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(verbatim: desk?.facts(kid: false) ?? TitleLine.words(kind: title.isMovie ? tr("Movie") : tr("TV show"), genres: title.genres.map(GenreNames.shown), year: title.releaseInfo, length: nil, rated: nil, seen: nil))
                        .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2).contentTransition(.opacity)
                }
                .padding(.horizontal, Theme.inset)
                if let desk { TitleButtons(desk: desk, trailer: false) } else { TitleButtons.room }
                Text(verbatim: desk?.title.story ?? title.description ?? "").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.75))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, Theme.inset).clipped()
                Group {
                    // A show whose details couldn't be had has no episode to play: it is asked for again.
                    if !title.isMovie, let desk, failed { MainButton(tr("Try again"), symbol: "arrow.clockwise") { desk.retry(app) } } else { play }
                }
                .padding(.horizontal, Theme.inset).padding(.bottom, 14)
            }
            .padding(.top, 8)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Theme.surface).clipShape(.rect(cornerRadius: 30))
        .contentShape(.rect(cornerRadius: 30))
        .onChange(of: app.playback == nil) { _, closed in if closed, middle { desk?.filmOver(app, seen: true) } }
        .task(id: middle) {
            // Cards that are only passed ask for nothing.
            guard middle, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            await Portraits.shared.look(for: title, app.browse)
            if desk == nil { desk = TitleDesk(title) }
            desk?.open(app)
        }
        .onChange(of: Reach.shared.on) { _, on in if on, middle, failed { desk?.retry(app) } }
        .playsTrailer(middle ? title : nil, in: middle ? spot : nil, after: .seconds(1), rests: middle, card: true) { await desk?.trailerIds(app) ?? [] }
    }

    private var top: some View {
        HStack {
            RoundButton("chevron.down", tr("Close"), go: close)
            Spacer()
            ShareLink(item: SharedTitle(type: ref.type, id: desk?.title.meta?.id ?? ref.id).address) {
                Image(systemName: "square.and.arrow.up").font(.body.weight(.semibold)).frame(width: 44, height: 44).background(.black.opacity(0.45), in: .circle)
            }
            .foregroundStyle(.white).accessibilityLabel(tr("Share"))
        }
        .padding(12)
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

    private var play: some View {
        let act = desk?.act(app) ?? MainAct(film: title.isMovie, episode: nil, begun: false)
        return MainButton(act.words, symbol: act.symbol, busy: desk?.title.meta == nil && !title.isMovie) { desk?.play(app) }
            .contextMenu { Button(tr("Sources"), systemImage: "list.bullet") { desk?.play(app, list: true) } }
            .accessibilityAction(named: tr("View details"), open)
    }
}

/// A page pulled up from a card: pulled down at its top, it goes back to it.
struct PullsBack: ViewModifier {
    let from: Bool
    @State private var pull = PullBack()
    @State private var left = false

    func body(content: Content) -> some View {
        if from {
            content
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { pull.touched(at: context.geometry.contentOffset.y + context.geometry.contentInsets.top) } else { pull.ended() }
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < -PullBack.far } action: { _, far in
                guard far, pull.goes(at: -PullBack.far - 1), !left else { return }
                left = true
                Way.shared.back()
            }
            .sensoryFeedback(.impact(weight: .light), trigger: left)
        } else { content }
    }
}
