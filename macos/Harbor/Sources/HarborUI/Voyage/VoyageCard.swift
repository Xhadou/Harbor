import HarborKit
import SwiftUI

extension VoyageTheme {
    /// The colour it is written in, from the `oklch()` the current app keeps.
    var colour: Color {
        let n = accent.dropFirst(6).dropLast().split(separator: " ").compactMap { Double($0) }
        return n.count == 3 ? Color(lightness: n[0], chroma: n[1], hue: n[2]) : Theme.accent
    }

    /// What stands where its picture hasn't come yet (themes.ts THEME_PALETTE).
    var ground: LinearGradient {
        let c: ((Double, Double, Double), (Double, Double, Double)) = switch id {
        case "heist": ((0.32, 0.10, 50), (0.14, 0.04, 30))
        case "dark": ((0.30, 0.10, 15), (0.10, 0.04, 20))
        case "laugh": ((0.55, 0.16, 75), (0.22, 0.08, 60))
        case "edge": ((0.32, 0.10, 200), (0.14, 0.04, 220))
        case "tears": ((0.36, 0.12, 240), (0.18, 0.06, 230))
        default: ((0.40, 0.10, 165), (0.16, 0.05, 185))
        }
        func colour(_ n: (Double, Double, Double)) -> Color { Color(lightness: n.0, chroma: n.1, hue: n.2) }
        return LinearGradient(colors: [colour(c.0), colour(c.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Small capitals over a part of the card.
struct VoyageKicker: View {
    let text: String
    var colour = Theme.inkSubtle
    init(_ text: String, _ colour: Color = Theme.inkSubtle) { self.text = text; self.colour = colour }
    var body: some View { Text(verbatim: text).font(.system(size: 11, weight: .semibold)).kerning(1.6).textCase(.uppercase).foregroundStyle(colour).lineLimit(1) }
}

/// Discover's voyage (voyage-banner.tsx): a card that says how it stands, and opens where it is to be
/// built and sailed.
struct VoyageCard: View {
    let model: AppModel
    let desk: VoyageDesk
    let nav: CardNav
    /// What Discover shows: what sails past before there is a voyage.
    let pool: [TitleRef]
    let width: CGFloat
    @State private var peek = VoyagePeek()
    @Environment(\.accessibilityReduceMotion) private var still

    static let row = "voyage"
    /// Fewer pictures than three don't make a card.
    static let fewest = 3
    nonisolated static let space = "voyage"

    @MainActor static func pool(_ feed: FeedModel, pick: TitleRef?) -> [TitleRef] {
        var had = Set(feed.hero.map(\.id) + [pick?.id].compactMap { $0 }), out: [TitleRef] = []
        for r in feed.rows {
            for t in r.items where t.poster != nil && t.background != nil && t.background != t.poster && !t.name.isEmpty && had.insert(t.id).inserted {
                out.append(t)
                if out.count == 8 { return out }
            }
        }
        return out
    }

    private var step: String { desk.book.active.map { "\($0.id):\($0.phase):\($0.route.count):\($0.isStuck)" } ?? "chooser" }

    var body: some View {
        let wide = width - Theme.pageInset * 2
        ZStack(alignment: .topLeading) {
            if desk.isOpen { VoyageOpen(model: model, desk: desk, nav: nav, peek: peek, wide: wide).transition(arrives) } else { intro(wide).transition(arrives) }
        }
        .frame(width: wide, alignment: .topLeading)
        .background(Theme.surface)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .lift(!desk.isOpen && nav.lit(CardID(row: Self.row, item: "open")).on, width: wide)
        .overlay(alignment: .topLeading) { VoyagePeekLayer(desk: desk, nav: nav, peek: peek, wide: wide) }
        .coordinateSpace(.named(Self.space))
        .padding(.horizontal, Theme.pageInset)
        .id(Self.row)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Harbor Voyages"))
        .onChange(of: step) { peek.close(); settle() }
        .onChange(of: desk.isOpen) { _, open in if !open { nav.home = nil; peek.close() } }
        .onDisappear { desk.close() }
    }

    /// What goes is gone before what comes is read, so the two sets of words don't stand in each other.
    private var arrives: AnyTransition {
        .asymmetric(insertion: (still ? AnyTransition.opacity : .opacity.combined(with: .offset(y: 8))).animation(.easeInOut(duration: 0.3).delay(0.12)), removal: AnyTransition.opacity.animation(.easeOut(duration: 0.14)))
    }

    /// What the keys stood on has gone with the step: on to what the next one is about.
    private func settle() {
        guard desk.isOpen, let f = nav.focus, f.row.hasPrefix(Self.row) else { return }
        let lines = Self.lines(desk, width - Theme.pageInset * 2)
        guard !lines.contains(where: { $0.row == f.row && $0.items.contains(f.item) }), let main = lines.first(where: { $0.row == VoyageOpen.main }), let first = main.items.first else { return }
        let id = CardID(row: main.row, item: first)
        nav.home = id
        nav.set(nav.justKeyed ? id : nil)
    }

    @MainActor static func lines(_ desk: VoyageDesk, _ wide: CGFloat) -> [CardNav.Line] {
        desk.isOpen ? [.init(row: row, items: ["close"])] + VoyageOpen.lines(desk, wide) : [.init(row: row, items: ["open"])]
    }

    // MARK: Closed

    private func intro(_ wide: CGFloat) -> some View {
        let v = desk.book.active, colour = v?.theme?.colour ?? Theme.accent, narrow = wide < 650
        let films = v.map { $0.pool.map(TitleRef.init).filter { $0.background != nil && $0.background != $0.poster } } ?? []
        return CardButton(id: CardID(row: Self.row, item: "open"), nav: nav, press: { _ in desk.open() }) { lit in
            ZStack(alignment: .leading) {
                VoyageStrip(films: Array((films.count >= 2 ? films : pool).prefix(8)), width: wide * 0.61 + 34, runs: !lit && model.pages.isEmpty)
                    .frame(width: wide, height: Self.height, alignment: .trailing)
                LinearGradient(stops: [.init(color: Theme.surface, location: 0), .init(color: Theme.surface, location: 0.4), .init(color: Theme.surface.opacity(0.88), location: 0.5), .init(color: Theme.surface.opacity(0.42), location: 0.64), .init(color: .clear, location: 0.8)],
                               startPoint: .leading, endPoint: .trailing).flipsForRightToLeftLayoutDirection(true)
                RadialGradient(colors: [colour.opacity(0.13), .clear], center: .topLeading, startRadius: 0, endRadius: wide * 0.5).flipsForRightToLeftLayoutDirection(true)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        VoyageKicker(tr("Harbor Voyages"), colour)
                        if desk.book.streak > 1 {
                            HStack(spacing: 3) {
                                Image(systemName: "flame.fill").font(.system(size: 10)).foregroundStyle(colour)
                                Text(verbatim: counted(desk.book.streak)).font(Typeface.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                            }
                            .padding(.horizontal, 8).frame(height: 20).background(Theme.fill, in: .capsule)
                        }
                    }
                    Text(v?.theme.map { tr($0.label) } ?? tr("Set a course")).font(.system(size: 30, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.8)
                    Text(pitch(v)).font(Typeface.body).lineSpacing(3).foregroundStyle(Theme.inkMuted).frame(maxWidth: 270, alignment: .leading)
                    Text(call(v)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 20).frame(height: 36).background(Theme.ink, in: .capsule).padding(.top, 4)
                }
                .multilineTextAlignment(.leading)
                .padding(narrow ? 24 : 28)
                .frame(width: wide * (narrow ? 0.76 : 0.47), alignment: .leading)
            }
            .frame(width: wide, height: Self.height)
        }
        .accessibilityLabel(tr("Open Voyages")).accessibilityValue("\(v?.theme.map { tr($0.label) } ?? tr("Set a course")). \(pitch(v))")
    }

    private static let height: CGFloat = 216

    private func pitch(_ v: Voyage?) -> String {
        guard let v else { return tr("A short run of films you'll actually finish. You pick every stop.") }
        if v.phase == .sailing { return tr("{done} of {total} watched so far.", ["done": v.picked.count(where: desk.isDone), "total": v.route.count]) }
        return v.isReady ? tr("Your queue is full. Start whenever you're ready.") : tr("{done} of {total} films picked.", ["done": v.route.count, "total": v.length])
    }

    private func call(_ v: Voyage?) -> String {
        guard let v else { return tr("Start a voyage") }
        return v.phase == .sailing ? tr("Continue your voyage") : v.isReady ? tr("Start voyage") : tr("Keep picking")
    }
}

// MARK: What sails past

/// Pictures leaning into each other that drift along behind the card. The window server moves them:
/// the app has nothing to do for it.
private struct VoyageStrip: NSViewRepresentable {
    let films: [TitleRef]
    let width: CGFloat
    let runs: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.layoutDirection) private var direction

    static let cell: CGFloat = 236, gap: CGFloat = 8, height: CGFloat = 216

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Drift, context: Context) -> CGSize? { CGSize(width: width, height: Self.height) }
    func makeNSView(context: Context) -> Drift { Drift() }

    func updateNSView(_ v: Drift, context: Context) {
        v.show(films, mirrored: direction == .rightToLeft)
        v.moves = !still && films.count > 1
        v.held = !runs
    }

    final class Drift: NSView {
        private let strip = NSHostingView(rootView: AnyView(EmptyView()))
        private var shown: [String] = []
        private var span: CGFloat = 0
        var moves = false { didSet { if moves != oldValue { start() } } }
        var held = false { didSet { if held != oldValue { pause() } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            strip.wantsLayer = true
            strip.sizingOptions = []
            addSubview(strip)
        }

        required init?(coder: NSCoder) { fatalError("not from a nib") }
        /// The card around it takes the pointer.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ films: [TitleRef], mirrored: Bool) {
            guard films.map(\.id) != shown else { return }
            shown = films.map(\.id)
            span = CGFloat(films.count) * (VoyageStrip.cell + VoyageStrip.gap)
            let twice = films.count > 1 ? films + films : films
            strip.rootView = AnyView(HStack(spacing: VoyageStrip.gap) { ForEach(Array(twice.enumerated()), id: \.offset) { VoyageCapsule(film: $1) } }
                .environment(\.layoutDirection, mirrored ? .rightToLeft : .leftToRight).fixedSize())
            needsLayout = true
            start()
        }

        override func layout() {
            super.layout()
            strip.frame = CGRect(x: 0, y: 0, width: max(span * 2, 1), height: bounds.height)
        }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); start() }

        private func start() {
            guard let l = strip.layer else { return }
            l.removeAnimation(forKey: "drift")
            guard moves, window != nil, span > 0 else { return }
            let a = CABasicAnimation(keyPath: "transform.translation.x")
            a.fromValue = 0
            a.toValue = -span
            a.duration = 48
            a.repeatCount = .infinity
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(a, forKey: "drift")
            pause()
        }

        /// Stands where it is, and goes on from there.
        private func pause() {
            guard let l = strip.layer else { return }
            if held, l.speed != 0 {
                l.timeOffset = l.convertTime(CACurrentMediaTime(), from: nil)
                l.speed = 0
            } else if !held, l.speed == 0 {
                let at = l.timeOffset
                (l.speed, l.timeOffset, l.beginTime) = (1, 0, 0)
                l.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) - at
            }
        }
    }
}

private struct VoyageCapsule: View {
    let film: TitleRef
    private static let lean = CGFloat(tan(8 * Double.pi / 180))

    var body: some View {
        let w = VoyageStrip.cell, h = VoyageStrip.height, over = h * Self.lean
        ZStack(alignment: .bottomLeading) {
            CardPicture(film.backdrop, width: w + over, height: h).frame(width: w + over, height: h).padding(.leading, -over / 2)
            LinearGradient(colors: [.clear, Theme.surface.opacity(0.9)], startPoint: UnitPoint(x: 0.75, y: 0.1), endPoint: .bottomLeading).flipsForRightToLeftLayoutDirection(true)
            HStack(alignment: .bottom, spacing: 10) {
                PosterPicture(title: film, width: 46, height: 68).frame(width: 46, height: 68).clipShape(.rect(cornerRadius: 4)).shadow(color: .black.opacity(0.6), radius: 7, y: 5)
                Text(verbatim: film.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(3).shadow(color: Theme.surface, radius: 4).padding(.bottom, 4)
            }
            .padding(.leading, 26).padding(.trailing, 20).padding(.bottom, 12)
        }
        .frame(width: w, height: h, alignment: .leading)
        .background(Theme.elevated)
        .clipShape(Leaning(by: over))
    }

    /// Both sides lean the same way, so one picture ends where the next begins.
    private struct Leaning: Shape {
        let by: CGFloat
        func path(in r: CGRect) -> Path {
            Path { p in
                p.addLines([CGPoint(x: r.minX + by / 2, y: r.minY), CGPoint(x: r.maxX + by / 2, y: r.minY), CGPoint(x: r.maxX - by / 2, y: r.maxY), CGPoint(x: r.minX - by / 2, y: r.maxY)])
                p.closeSubpath()
            }
        }
    }
}
