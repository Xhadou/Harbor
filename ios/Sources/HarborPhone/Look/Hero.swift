import HarborKit
import SwiftUI

/// Artwork to the page's top edge that melts into the page, and grows when the page is pulled down. What stands
/// on it lies at its lower edge.
struct Banner<Words: View>: View {
    let url: String?
    /// Where the first leads to nothing.
    var or: String?
    /// That of the card the page grows out of, where it is another one.
    var before: String?
    let height: CGFloat
    var stretches = true
    /// A standing picture, as wide as the page.
    var tall = false
    /// Where its title's trailer plays, over the picture and under all else.
    var trailer: TrailerStage.Spot?
    /// Not in front yet, only beside what is.
    var beside = false
    /// One of several side by side, which are swiped.
    var slides = false
    /// What the picture ends in at its foot: the page's black, or a lighter one where its edge is to be seen.
    var foot = Color.black
    @Environment(\.pageWidth) private var width
    @Environment(\.pullRoom) private var room
    @Environment(\.displayScale) private var scale
    @ViewBuilder let words: () -> Words

    var body: some View {
        let height = height, stretches = stretches, slides = slides, room = room, side = bannerSide(tall: tall, height: height, width: width)
        Art(url: bannerFile(url, tall: tall, side: side, scale), or: or, first: url, before: before, waits: Art.waits(beside: beside, DownloadNet.shared.way), side: side, keeps: .top)
            .frame(height: height).frame(maxWidth: .infinity)
            .overlay { if let trailer { TrailerBehind(spot: trailer) } }
            .visualEffect { c, g in
                let f = g.frame(in: .scrollView(axis: .vertical)), up = stretches ? max(0, -f.minY - room) : 0
                return c.offset(x: slides ? Depth.held(g.frame(in: .scrollView(axis: .horizontal)).minX) : 0, y: Depth.held(-up)).opacity(Depth.light(up, of: height))
            }
            .clipped()
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.4),
                                       .init(color: .black.opacity(0.55), location: 0.68), .init(color: foot, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .visualEffect { c, g in
                let y = stretches ? max(0, g.frame(in: .scrollView(axis: .vertical)).minY + room) : 0
                return c.scaleEffect((height + y) / height, anchor: .bottom)
            }
            .overlay(alignment: .bottom) { words() }
    }
}

/// The picture lies further back than the words on it: whichever way the page goes, it goes half as far. In Apple's TV app
/// it went 159 points of a screenshot while its page went 318, and had lost a seventh of its light by then.
enum Depth {
    /// How far a picture is held back that has been moved this far.
    nonisolated static func held(_ moved: CGFloat) -> CGFloat { -moved / 2 }
    nonisolated static func light(_ up: CGFloat, of height: CGFloat) -> Double { 1 - 0.8 * Double(min(1, max(0, up / max(1, height)))) }
}

/// The longer side a banner's picture is drawn at.
private func bannerSide(tall: Bool, height: CGFloat, width: CGFloat) -> CGFloat { tall ? max(height, width * 1.5) : height * 16 / 9 }

/// The file it is drawn from. A lying picture is cut to a tall frame: only its middle is seen, so it is drawn more than twice
/// as wide as the page, and a card's file, or one made for the page's width, would be soft for good.
func bannerFile(_ url: String?, tall: Bool, side: CGFloat, _ scale: CGFloat) -> String? {
    guard !tall, let url, let wide = url.firstMatch(of: /\/t\/p\/w(\d+)\//).flatMap({ Int($0.1) }) else { return url }
    // Posters come narrower, and stand in where a title has no other picture.
    return wide < 780 ? tmdbSize(url, "w1280") : sharpBackdrop(url, side * scale)
}

/// Whether the big picture goes on by itself: only while it is seen, left alone, and nobody asked for less.
struct HeroTurning: Equatable {
    var count = 0
    var shown = true
    /// Something lies over the page: a sheet, a film.
    var covered = false
    var touched = false
    /// Reduce Motion.
    var still = false
    /// The page is read out.
    var spoken = false
    /// The app isn't in front.
    var away = false
    /// Its title's trailer is seen in its place.
    var plays = false
    var goes: Bool { count > 1 && shown && !covered && !touched && !still && !spoken && !away && !plays }
}

extension View {
    /// Whether at least this much of it is within the page that scrolls it. The system's `onScrollVisibilityChange` said no to a picture
    /// that came in another one's place, and never again yes.
    func onSeen(share: CGFloat, _ say: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool.self) { g in
            guard let page = g.bounds(of: .scrollView(axis: .vertical)), g.size.height > 0 else { return true }
            return min(page.maxY, g.size.height) - max(page.minY, 0) >= g.size.height * share
        } action: { say($0) }
    }
}

/// The big picture of a page: a few titles, turned by hand and without an end, and by itself once it was left alone.
struct HeroPager: View {
    let titles: [TitleRef]
    let height: CGFloat
    /// The page itself has something lying over it.
    var covered = false
    /// It hangs from the screen's top edge: as wide as the page, with a rounded foot.
    var hangs = false
    @State private var front: String?
    @Environment(\.pageWidth) private var page
    static let corner: CGFloat = 30

    var body: some View {
        // Other titles are another picture, which comes over this one and begins where this one was, if that is still among them.
        ZStack { HeroSlides(titles: titles, height: height, covered: covered, hangs: hangs, front: $front).id(titles.map(\.id)).transition(.opacity) }
            .clipShape(HangingFoot(corner: hangs ? Self.corner : 0))
            .animation(Motion.screen, value: titles.map(\.id))
    }
}

/// Cuts the foot round and nothing else: a picture grown by a pull reaches as far up as it likes.
private struct HangingFoot: Shape {
    let corner: CGFloat

    func path(in r: CGRect) -> Path {
        var up = r
        up.origin.y -= r.height
        up.size.height += corner > 0 ? r.height : r.height * 2
        return UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner).path(in: up)
    }
}

private struct HeroSlides: View {
    let titles: [TitleRef]
    let height: CGFloat
    let covered: Bool
    let hangs: Bool
    /// The title in front.
    @Binding var front: String?
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.zoom) private var zoom
    @Environment(\.pageWidth) private var width
    @Environment(\.displayScale) private var scale
    @Environment(\.scenePhase) private var scene
    @Environment(\.pulledDown) private var pulled
    @Environment(\.heroPlays) private var plays
    /// The slide in front. Each title has many, so that the last is followed by the first.
    @State private var at: Int?
    @State private var touched = false
    @State private var seen = true
    @State private var here = false
    @State private var place = UUID()
    @State private var stage = TrailerStage.shared
    /// Those between the one that was in front and the one that was pressed for, while they go by.
    @State private var passing: ClosedRange<Int>?
    /// How much of a still picture's time has gone by.
    @State private var gone = 0.0

    private var spot: TrailerStage.Spot? { titles.isEmpty ? nil : spot(of: at ?? middle) }
    /// Each slide's own: the one that was swiped away fades out where it is.
    private func spot(of slide: Int) -> TrailerStage.Spot? { plays ? .init(place: place, title: title(slide).id, slide: slide) : nil }
    private var rounds: Int { titles.count > 1 && !spoken ? 60 : 1 }
    private var middle: Int { titles.count * (rounds / 2) }
    private var now: Int { titles.isEmpty ? 0 : (at ?? middle) % titles.count }
    private func title(_ slide: Int) -> TitleRef { titles[slide % titles.count] }

    private var turning: HeroTurning {
        HeroTurning(count: titles.count, shown: here && seen, covered: covered || app.covered || !app.pages.isEmpty || app.playback != nil || Way.shared.settings != nil || Way.shared.deck != nil,
                    touched: touched || pulled, still: reduceMotion, spoken: spoken, away: scene != .active, plays: stage.shows(spot))
    }

    var body: some View {
        ScrollView(.horizontal) {
            // Not a lazy stack: that one drops the slide in front as soon as it is told to go on, and the page is black
            // until the next one is there. Only the one in front and its neighbours are made.
            HStack(spacing: 0) {
                ForEach(0..<titles.count * rounds, id: \.self) { i in
                    Group { if abs(i - (at ?? middle)) <= 1 || passing?.contains(i) == true { slide(title(i), at: i).transition(.identity) } else { Color.clear } }
                        .frame(width: width, height: height).accessibilityHidden(i != (at ?? middle))
                        // Grown by a pull it is wider than the page: the next one would lie over its edge.
                        .zIndex(i == (at ?? middle) ? 1 : 0)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $at).scrollIndicators(.hidden).scrollClipDisabled()
        .frame(height: height)
        .onScrollPhaseChange { _, p in touched = p == .tracking || p == .interacting || p == .decelerating }
        .onSeen(share: 0.3) { seen = $0 }
        .overlay(alignment: .bottom) { if titles.count > 1 { HeroDots(count: titles.count, now: now, spot: spot, gone: reduceMotion || spoken ? 1 : gone, go: go).offset(y: hangs ? 0 : HeroDots.below) } }
        .overlay(alignment: .bottomTrailing) { TrailerSign(spot: spot).padding(.trailing, 10).padding(.bottom, hangs ? 44 : 25) }
        .playsTrailer(titles.indices.contains(now) ? titles[now] : nil, in: spot, after: .seconds(1.5), rests: here && seen && !touched && !pulled && !covered, next: titles.count > 1 ? titles[(now + 1) % titles.count] : nil)
        .onAppear { here = true }.onDisappear { here = false }
        .onChange(of: rounds, initial: true) { at = middle + (titles.firstIndex { $0.id == front } ?? 0) }
        .onChange(of: now, initial: true) { was, now in
            if titles.indices.contains(now) { front = titles[now].id }
            if was != now, titles.indices.contains(was) { stage.again(titles[was].id) }
        }
        // Again once there is a session: at launch the titles are there before it.
        .task(id: Learnt(at: now, keyed: app.browse?.hasKey)) { await learn() }
        .task(id: Turn(at: now, goes: turning.goes)) { await turn() }
    }

    private func turn() async {
        withAnimation(Motion.quick) { gone = 0 }
        guard turning.goes else { return }
        var time = 8.0
        if let spot {
            // One whose trailer was seen to the end has been looked at.
            if stage.ended.contains(spot.title) { time = 0.8 }
            // A trailer that is on its way is waited for, and only a picture that stays one has its time counted.
            for _ in 0..<30 {
                guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
                if stage.awaited != spot { break }
            }
        }
        withAnimation(.linear(duration: time)) { gone = 1 }
        guard (try? await Task.sleep(for: .seconds(time))) != nil else { return }
        step(1)
    }

    /// To the one whose dot was pressed, the shorter way round.
    private func go(to i: Int) {
        let n = titles.count, ahead = (i - now + n) % n
        step(rounds == 1 ? i - now : ahead * 2 > n ? ahead - n : ahead)
    }

    private struct Turn: Equatable { var at: Int, goes: Bool }
    private struct Learnt: Equatable { var at: Int, keyed: Bool? }

    private func step(_ by: Int) {
        let from = at ?? middle, next = from + by
        guard by != 0 else { return }
        // Past the last: the first of the round in the middle is the same title.
        guard (0..<titles.count * rounds).contains(next) else { return at = middle }
        let way = min(from, next)...max(from, next)
        passing = way
        withAnimation(Motion.pick(.smooth(duration: 0.7 + 0.1 * Double(abs(by))), reduce: reduceMotion)) { at = next } completion: { if passing == way { passing = nil } }
    }

    /// What is shown, then what may be next, with its picture.
    private func learn() async {
        guard !titles.isEmpty else { return }
        let n = titles.count
        for t in [titles[now], titles[(now + 1) % n], titles[(now + n - 1) % n]] {
            await Portraits.shared.look(for: t, app.browse, unseen: t.id == titles[(now + 1) % n].id)
            // Over mobile data a neighbour's sharp picture isn't fetched before it is in front.
            if t.id == titles[now].id || DownloadNet.shared.way == .wifi, let p = Portraits.shared.picture(t, app.browse) {
                let side = bannerSide(tall: p.tall, height: height, width: width)
                if let url = bannerFile(p.url, tall: p.tall, side: side, scale) { ImageCache.shared.prefetch([url], pixels: Art.pixels(side, scale)) }
            }
            guard !Task.isCancelled else { return }
        }
        await app.extras.hero.learn(titles[now])
        await app.extras.hero.learn(titles[(now + 1) % n])
    }

    private var deck: DeckSource { let all = titles; return DeckSource(row: "hero \(all.first?.id ?? "")", titles: { all }) }

    /// Its card, as a poster opens; the page itself where cards aren't dealt.
    private func view(_ t: TitleRef, from source: String) {
        if !Way.shared.deals(deck, at: t.id) { Way.shared.open(t, from: source) }
    }

    private func slide(_ t: TitleRef, at i: Int) -> some View {
        let source = "hero|\(i)", picture = Portraits.shared.picture(t, app.browse)
        return Banner(url: picture?.url, or: t.backdrop, height: height, tall: picture?.tall == true, trailer: spot(of: i), beside: i != (at ?? middle), slides: true, foot: hangs ? Theme.surface : .black) {
            VStack(spacing: 14) {
                TitleMark(t, width: 270, height: 100)
                    .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
                HeroFacts(title: t)
                if !size.isAccessibilitySize, let d = t.description, !d.isEmpty { Text(d).font(.subheadline).multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 34) }
                HStack(spacing: 12) {
                    MainButton(app.playWord(t), symbol: "play.fill", wide: false) { app.playTitle(t) }
                    if let b = app.browse, !b.isKid {
                        let saved = b.isSaved(t)
                        RoundButton(saved ? "checkmark" : "plus", saved ? tr("Remove from watchlist") : tr("Add to watchlist")) { app.save(t, !saved) }
                            .sensoryFeedback(.impact(weight: .light), trigger: saved)
                    }
                }
            }
            .foregroundStyle(Theme.ink).padding(.bottom, hangs ? 40 : 24)
            .scrollTransition(axis: .horizontal) { c, p in c.opacity(1 - abs(p.value) * 1.6) }
        }
        .contentShape(.rect).growsPage(source, zoom)
        // Where its card grows out of it: only the slide that is on the screen says so.
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
            if let window = System.window?.bounds, window.contains(CGPoint(x: f.midX, y: window.midY)) { Way.shared.posters["\(deck.row)|\(t.id)"] = CardOrigin(frame: f, wide: false, hero: true) }
        }
        .onTapGesture { view(t, from: source) }
        .accessibilityAction(named: tr("View details")) { view(t, from: source) }
    }
}

/// Which one is in front, and how much of its time has gone by: its trailer's, or a still picture's. Pressed, a dot leads to its title.
struct HeroDots: View {
    let count: Int, now: Int
    let spot: TrailerStage.Spot?
    let gone: Double
    let go: (Int) -> Void
    @State private var stage = TrailerStage.shared
    private static let dot: CGFloat = 7.5, pill: CGFloat = 25, gap: CGFloat = 9.5, side: CGFloat = 22, tall: CGFloat = 40
    /// The dots are small, and what is pressed for them isn't: it reaches from the buttons to below the picture.
    static let below: CGFloat = 16

    /// The dot nearest to where the row was pressed.
    static func nearest(_ x: CGFloat, count: Int, now: Int) -> Int {
        let middles = (0..<count).map { i in side + CGFloat(i) * (dot + gap) + (i > now ? pill - dot : 0) + (i == now ? pill : dot) / 2 }
        return middles.indices.min { abs(middles[$0] - x) < abs(middles[$1] - x) } ?? now
    }

    var body: some View {
        let done = stage.shows(spot) ? stage.done : spot.map { stage.ended.contains($0.title) } == true ? 1 : gone
        HStack(spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(.white.opacity(0.35)).frame(width: i == now ? Self.pill : Self.dot, height: Self.dot)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: i == now ? Self.dot + (Self.pill - Self.dot) * done : Self.dot).opacity(i == now ? 1 : 0) }
            }
        }
        .animation(Motion.quick, value: now)
        .padding(.horizontal, Self.side).frame(height: Self.tall).contentShape(.rect)
        .onTapGesture { go(Self.nearest($0.x, count: count, now: now)) }
        .accessibilityHidden(true)
    }
}

/// What it is, when and how long, on one line.
struct HeroFacts: View {
    let title: TitleRef
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let known = app.extras.hero.facts[title.id], genres = title.genres.isEmpty ? known?.genres ?? [] : title.genres
        let words = [title.isMovie ? tr("Movie") : tr("TV show")]
            + heroFacts(when: (known?.when ?? title.releaseInfo).map(LineWords.years), length: lengthShown(known?.length ?? title.runtime), genres: genres.prefix(2).map(GenreNames.shown))
        Text(verbatim: words.joined(separator: " · ")).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.72))
            .multilineTextAlignment(.center).lineLimit(size.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.8)
            .contentTransition(.opacity).padding(.horizontal, Theme.inset)
    }
}

/// A running time in the app's own words: addons say "148 min", "2h 28min" or "148", in English.
func lengthShown(_ said: String?) -> String? {
    guard let said = said?.lowercased(), !said.isEmpty else { return nil }
    let hours = said.firstMatch(of: /(\d+)\s*h/).flatMap { Int($0.1) } ?? 0
    let rest = hours > 0 ? said.replacing(/^.*?h[a-z]*\.?/, with: "") : said
    let minutes = hours * 60 + (rest.firstMatch(of: /\d+/).flatMap { Int($0.output) } ?? 0)
    return minutes > 0 ? tr("{n} min", ["n": minutes]) : nil
}
