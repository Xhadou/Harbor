import HarborKit
import SwiftUI

/// The big picture at the top of Home and the browse pages: a title's backdrop, its logo, what it
/// is and Play. Changes every 13 seconds, by its markers and arrows, or by dragging it sideways
/// (hero-carousel.tsx, hero.tsx).
struct HeroView: View {
    let model: AppModel
    let items: [TitleRef]
    let height: CGFloat
    let nav: CardNav
    /// Home's own: trailers play in it, and it says where a title ranks.
    var home = false
    /// The page's titles aren't begun from here, so their pages are all it offers (Anime).
    var opens = false
    /// Its picture runs on behind the rows that follow, which stay where they were.
    var sinks = false

    /// How far below its own room the picture goes.
    private var drop: CGFloat { sinks ? (height * 0.3).rounded() : 0 }
    private var tall: CGFloat { height + drop }

    /// One on show beside the current one: how many places to its right, or left.
    private struct Beside: Equatable { var id: String; var place: Int }

    /// The title on show. Fresher lists may come in under it.
    @State private var shown: String?
    @State private var beside: [Beside] = []
    /// The side a newcomer comes in from; 0 where it only fades in.
    @State private var side = 0
    @State private var turns = 0
    @State private var drag: CGFloat?
    @State private var width: CGFloat = 0
    /// What is left of the slide's time: it stands still while its trailer plays or someone reads.
    @State private var left = Self.period
    @State private var over = false
    @State private var inView = true
    @State private var trailer = BackdropTrailer()

    static let row = "hero"
    static let buttons = ["play", "info"]
    static func buttons(opens: Bool) -> [String] { opens ? ["info"] : buttons }
    static let period = 13.0
    private static let gap: CGFloat = 22
    private static let slide = Animation.timingCurve(0.32, 0.72, 0.24, 1, duration: 0.72)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cardLook) private var look
    @Environment(\.displayScale) private var displayScale

    private var index: Int { shown.flatMap { id in items.firstIndex { $0.id == id } } ?? 0 }

    var body: some View {
        let index = index, item = items[index], many = items.count > 1
        ZStack {
            ForEach(slides(item)) { s in
                HeroSlide(model: model, title: s.title, height: tall, drop: drop, nav: nav, trailer: s.place == 0 ? trailer : nil, home: home, opens: opens)
                    .equatable()
                    .opacity(s.place == 0 || drag != nil ? 1 : reduceMotion ? 0 : 0.42)
                    .offset(x: reduceMotion ? 0 : CGFloat(s.place) * span + (drag ?? 0))
                    .zIndex(s.place == 0 ? 1 : 0)
                    .allowsHitTesting(s.place == 0 && drag == nil)
                    .accessibilityHidden(s.place != 0)
                    .transition(side == 0 || reduceMotion ? .opacity : .asymmetric(insertion: .modifier(active: ComesIn(x: CGFloat(side) * span, dim: 0.42), identity: ComesIn(x: 0, dim: 1)), removal: .opacity))
            }
        }
        .frame(height: tall)
        .onChange(of: trailer.showing) { _, on in if home { model.heroPlays = on } }
        .onDisappear { if home { model.heroPlays = false } }
        // A hairline of artwork shows along the bottom edge otherwise; cover it.
        .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1).allowsHitTesting(false) }
        .contentShape(Above(drop: drop))
        .gesture(press(item))
        .panelMenu {
            if let b = model.browse { TitleMenu(model: model, session: b, title: item, plays: !opens) }
            PanelRule()
            PictureMenuItems(model: model, picture: item.backdrop, name: item.name)
        }
        .overlay {
            if many {
                HStack {
                    HeroArrow(symbol: "chevron.left", words: tr("Previous")) { turn(to: (index - 1 + items.count) % items.count, from: -1) }
                    Spacer()
                    HeroArrow(symbol: "chevron.right", words: tr("Next")) { turn(to: (index + 1) % items.count, from: 1) }
                }
                // Left is back in every language, as the pictures are dragged.
                .environment(\.layoutDirection, .leftToRight)
                .padding(.bottom, drop)
            }
        }
        .overlay(alignment: .bottom) {
            if many {
                HeroMarkers(count: items.count, at: index, runs: runs, fills: !reduceMotion) { i in turn(to: i, from: i > self.index ? 1 : -1) }
                    .padding(.bottom, 4 + drop)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if home { TrailerSoundButton(model: model, trailer: trailer, title: item, place: .home).padding(.trailing, 24).padding(.bottom, 20 + drop) }
        }
        .onHover { over = $0 }
        .onScrollVisibilityChange(threshold: 0.1) { inView = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .runsTrailer(trailer, .home, model: model, title: item, wanted: home && model.settings?["heroTrailers"]?.bool == true && inFront && drag == nil)
        .task(id: Ahead(ids: items.map(\.id), pixels: ahead)) {
            // Not at every step of a window being resized.
            guard let ahead, (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
            ImageCache.shared.prefetch(items.compactMap { heroArt($0.backdrop, full: look.fullHero) }, pixels: ahead)
        }
        .task(id: item.id) {
            let desk = model.extras.hero
            await desk.learn(item)
            if many { await desk.learn(items[(index + 1) % items.count]) }
            if home { await desk.rank() }
        }
        .task(id: Turn(id: item.id, runs: runs)) {
            guard runs else { return }
            let began = Date()
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled else { left = max(0, left - Date().timeIntervalSince(began)); return }
            turn(to: (self.index + 1) % items.count, from: 1)
        }
        // Last, so the rows that follow are laid over the picture's foot.
        .padding(.bottom, -drop)
    }

    private struct Turn: Equatable { var id: String; var runs: Bool }
    private struct Ahead: Equatable { var ids: [String]; var pixels: Int? }
    /// What the slides will ask for, once the page's width is known.
    private var ahead: Int? {
        width > 0 ? Self.picturePixels(width: width + Chrome.shared.inset, height: tall, perPoint: displayScale * Chrome.shared.scale, full: look.fullHero) : nil
    }

    /// The long side a big picture is decoded at: the screen's own dots where it is shown, so two fit in
    /// memory rather than one. The height counts for a picture wider than the frame, which fills it from there.
    static func picturePixels(width: CGFloat, height: CGFloat, perPoint: CGFloat, full: Bool) -> Int {
        ImageCache.bucket(min(max(width, height * 2.4) * perPoint, full ? 3840 : 2560))
    }
    private var inFront: Bool { model.pages.isEmpty && !model.playerCovers && model.trailer == nil && model.phase == .main }
    private var runs: Bool { items.count > 1 && !over && drag == nil && inView && inFront && !(home && trailer.showing) }
    /// From one slide to the next, the part beneath the sidebar with it.
    private var span: CGFloat { width + Chrome.shared.inset + Self.gap }

    // MARK: Turning

    private struct Slide: Identifiable { var title: TitleRef; var place: Int; var id: String { title.id } }

    private func slides(_ item: TitleRef) -> [Slide] {
        [Slide(title: item, place: 0)] + beside.compactMap { b in b.id == item.id ? nil : items.first { $0.id == b.id }.map { Slide(title: $0, place: b.place) } }
    }

    private func turn(to i: Int, from s: Int) {
        guard items.indices.contains(i), i != index else { return }
        let was = items[index].id, next = items[i].id
        // One that is on its way out is taken up from where it is.
        let by = beside.first { $0.id == next }?.place ?? s
        turns += 1
        let mine = turns
        trailer.reel.close()
        left = Self.period
        side = by.signum()
        withAnimation(Motion.pick(Self.slide, reduce: reduceMotion)) {
            beside = (beside.filter { $0.id != next && $0.id != was } + [Beside(id: was, place: 0)]).map { Beside(id: $0.id, place: $0.place - by) }
            shown = next
            drag = nil
        } completion: { settled(mine) }
    }

    private func settled(_ mine: Int) {
        guard mine == turns, drag == nil else { return }
        beside = []
        side = 0
    }

    // MARK: The pointer

    /// A press opens the title; a drag takes the pictures along.
    private func press(_ item: TitleRef) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .pages)
            .onChanged { g in
                let x = g.translation.width
                guard drag != nil || HeroDrag.isDrag(x), items.count > 1 else { return }
                if drag == nil { begin(item) }
                drag = HeroDrag.place(x, width: max(width, 1), first: index == 0, last: index == items.count - 1)
            }
            .onEnded { g in
                guard drag != nil else {
                    // With Control it asked for the menu.
                    if !HeroDrag.isDrag(g.translation.width), !HeroDrag.isDrag(g.translation.height), !NSEvent.modifierFlags.contains(.control) { model.open(item) }
                    return
                }
                let step = HeroDrag.lands(g.translation.width, speed: g.velocity.width, width: max(width, 1), first: index == 0, last: index == items.count - 1)
                if step != 0 { return turn(to: index + step, from: step) }
                turns += 1
                let mine = turns
                withAnimation(Motion.pick(Self.slide, reduce: reduceMotion)) { drag = nil } completion: { settled(mine) }
            }
    }

    private func begin(_ item: TitleRef) {
        turns += 1
        side = 0
        let i = index
        beside = [i > 0 ? Beside(id: items[i - 1].id, place: -1) : nil, i + 1 < items.count ? Beside(id: items[i + 1].id, place: 1) : nil].compactMap { $0 }
        nav.set(nil)
    }
}

/// All but a strip along the bottom, where the rows have the pointer.
private struct Above: Shape {
    var drop: CGFloat
    func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: max(0, r.height - drop))) }
}

/// A slide coming in from the side.
private struct ComesIn: ViewModifier {
    let x: CGFloat, dim: Double
    func body(content: Content) -> some View { content.offset(x: x).opacity(dim) }
}

/// One title of the big picture. Drawn again only when something of its own changes, not as it is dragged.
private struct HeroSlide: View, @MainActor Equatable {
    let model: AppModel
    let title: TitleRef
    let height: CGFloat
    /// How much of that height lies behind the rows that follow.
    let drop: CGFloat
    let nav: CardNav
    /// The current one's.
    let trailer: BackdropTrailer?
    let home: Bool
    let opens: Bool
    @Environment(\.cardLook) private var look
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (a: Self, b: Self) -> Bool { a.title == b.title && a.height == b.height && a.drop == b.drop && a.trailer === b.trailer && a.home == b.home && a.opens == b.opens }

    var body: some View {
        // How much of the page's scrolling the picture holds back.
        let lag = reduceMotion ? 0 : 0.4
        ZStack(alignment: .bottomLeading) {
            ZStack {
                ZStack {
                    GeometryReader { g in
                        let pixels = HeroView.picturePixels(width: g.size.width, height: height, perPoint: displayScale * Chrome.shared.scale, full: look.fullHero)
                        // RemoteImage takes points and counts two dots to each.
                        RemoteImage(g.size.width > 0 ? heroArt(title.backdrop, full: look.fullHero) : nil, width: CGFloat(pixels) / 2, height: 0, sharpens: true)
                            .frame(width: g.size.width, height: height)
                            .clipped()
                    }
                    .frame(height: height)
                    if let trailer { BackdropReel(trailer: trailer).frame(height: height) }
                }
                .visualEffect { picture, place in picture.offset(y: max(0, -place.frame(in: .scrollView(axis: .vertical)).minY) * lag) }
                HeroShade(curve: drop > 0 ? HeroShade.long : HeroShade.short, strength: look.heroShadow)
            }
            .frame(height: height)
            .clipped()
            .underSidebar()
            .allowsHitTesting(false)
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.72), location: 0), .init(color: Theme.canvas.opacity(0.3), location: 0.36), .init(color: .clear, location: 0.64)],
                           startPoint: .leading, endPoint: .trailing)
                .opacity(look.heroShadow)
                .underSidebar()
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                if home { RankPill(model: model, title: title).padding(.bottom, 16).zIndex(1) }
                TitlePlate(title: title, logoHeight: 96, logoWidth: 320, fontSize: 40, nameWidth: 440)
                if let d = title.description, !d.isEmpty {
                    Text(d)
                        .font(.system(size: max(13, CGFloat(15).fitted)))
                        .foregroundStyle(Theme.ink.opacity(0.86))
                        .lineSpacing(3)
                        .lineLimit(2)
                        .frame(maxWidth: CGFloat(400).fitted, alignment: .leading)
                        .padding(.top, 14)
                }
                HeroFactsLine(model: model, title: title).padding(.top, 10)
                HStack(spacing: 8) {
                    if opens {
                        ArtAction(id: CardID(row: HeroView.row, item: "info"), nav: nav, primary: true, live: trailer != nil, title: tr("View details"), symbol: "info.circle") { model.open(title) }
                    } else {
                        ArtAction(id: CardID(row: HeroView.row, item: "play"), nav: nav, primary: true, live: trailer != nil, title: model.playWord(title), symbol: "play.fill") { model.playTitle(title) }
                        ArtAction(id: CardID(row: HeroView.row, item: "info"), nav: nav, live: trailer != nil, title: tr("More info"), symbol: "info.circle") { model.open(title) }
                    }
                }
                .onHover { trailer?.held = $0 }
                .padding(.top, 16)
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, 44 + drop)
        }
        .frame(height: height)
    }
}

/// When, how long and what kind, with the scores beside it.
private struct HeroFactsLine: View {
    let model: AppModel
    let title: TitleRef

    var body: some View {
        let known = model.extras.hero.facts[title.id]
        let genres = title.genres.isEmpty ? known?.genres ?? [] : title.genres
        let words = heroFacts(when: known?.when ?? title.releaseInfo, length: known?.length ?? title.runtime, genres: genres.map(GenreNames.shown))
        HStack(spacing: 12) {
            if !words.isEmpty { Text(verbatim: words.joined(separator: " · ")).foregroundStyle(Theme.inkMuted).lineLimit(1).layoutPriority(-1).contentTransition(.opacity) }
            if let n = known?.imdb, model.flag("showImdbBadge") { score(.imdb, nil, n) }
            if let rt = known?.rt, model.flag("showRtBadge") { score(.rt, rt, rt.text) }
        }
        .font(.system(size: max(12, CGFloat(13).fitted)))
        // It stands there from the start, so nothing moves when the rest is known.
        .frame(height: 18)
    }

    private func score(_ of: TitleScore.Source, _ s: TitleScore?, _ words: String) -> some View {
        HStack(spacing: 6) {
            ScoreMark(source: of, score: s, height: 14)
            Text(verbatim: words).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(of.said.name) \(words)")
        .transition(.opacity)
    }
}

/// "#1 in Movies Today"; under the pointer, the title's places in the other lists.
private struct RankPill: View {
    let model: AppModel
    let title: TitleRef
    @State private var over = false

    var body: some View {
        let places = model.extras.hero.places(title)
        if let first = HeroPlaces.first(places, feed: HeroFeed(rawValue: model.setting("heroFeed")?.string ?? "") ?? .trending) {
            HStack(spacing: 6) {
                Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkMuted)
                Text(tr("#{position} in {label} Today", ["position": first.number, "label": title.isMovie ? tr("Movies") : tr("TV")]))
            }
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Theme.canvas.opacity(0.85), in: .rect(cornerRadius: 6))
            .contentShape(Rectangle())
            .onHover { h in withAnimation(Motion.quick) { over = h } }
            .overlay(alignment: .topLeading) {
                if over { list(places).offset(y: 36).transition(.opacity.combined(with: .offset(y: 4))) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("#{position} in {label} Today", ["position": first.number, "label": title.isMovie ? tr("Movies") : tr("TV")]))
            .accessibilityValue(places.map { "\($0.list.rawValue) #\($0.number)" }.joined(separator: ", "))
            .transition(.opacity)
        }
    }

    private func list(_ places: [HeroPlace]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr("Consensus ranking")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.bottom, 6)
            ForEach(places) { p in
                HStack(spacing: 8) {
                    if let i = BundledArt.image("scores/\(p.list.picture)") {
                        Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(width: 18, height: 18)
                            .clipShape(.rect(cornerRadius: p.list == .tmdb || p.list == .simkl ? 9 : 0))
                    }
                    Text(verbatim: p.list.rawValue).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(verbatim: "#\(p.number)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                }
                .padding(.vertical, 5)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 248)
        .background(Theme.elevated, in: .rect(cornerRadius: 12))
        .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
        .allowsHitTesting(false)
    }
}

private extension HeroPlace.List {
    var picture: String {
        switch self {
        case .tmdb: "tmdb.png"
        case .trakt: "trakt.svg"
        case .simkl: "simkl.png"
        case .cinemeta: "stremio.png"
        }
    }
}
