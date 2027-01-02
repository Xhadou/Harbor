import HarborKit
import SwiftUI

/// Home: the hero, Continue Watching, then the addons' catalogues. Arrow keys move between cards,
/// Return opens one.
struct HomeView: View {
    let model: AppModel
    @State fileprivate var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @State private var tip = false
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth), rows = model.home.rows, hero = model.shownHero, first = model.continueLeads, series = model.seriesPlace, more = model.extras.homeMore
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 44) {
                    if viewport.width > 0 {
                        if first { again(sizes).padding(.top, 72) }
                        if hero.isEmpty { PageHeading(title: Place.home.title) } else {
                            HeroView(model: model, items: hero, height: heroHeight(viewport.height), nav: nav, home: true, sinks: true)
                                .overlay(alignment: .top) { if first { LinearGradient(colors: [Theme.canvas, Theme.canvas.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 90).underSidebar().allowsHitTesting(false) } }
                                .overlay(alignment: .topTrailing) { if model.arranging { hidesHero.padding(.top, first ? 24 : 60).padding(.trailing, Theme.pageInset).transition(.opacity) } }
                                .padding(.bottom, -8).id(HeroView.row)
                        }
                        if tip { TmdbTip(model: model, shown: $tip) }
                        if !first { again(sizes) }
                        ServicesRow(model: model, nav: nav, sizes: sizes)
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                            if i == series { SeriesRow(model: model, nav: nav, sizes: sizes) }
                            Group {
                                if row.isGroups { GroupsRow(model: model, nav: nav, row: row, sizes: sizes) } else if row.isFolders { FoldersRow(model: model, nav: nav, row: row, sizes: sizes) } else {
                                    TitleRow(model: model, session: model.browse, nav: nav, row: row.id, title: row.title, addon: row.addon, items: more.items(row), ranked: row.ranked == true, sizes: sizes, first: i < 2,
                                             all: more.page(row).map { page in { model.open(page) } }, more: { more.more(row) }).equatable()
                                }
                            }
                            .modifier(ArrangedRow(model: model, nav: nav, row: row))
                        }
                        if rows.count <= series { SeriesRow(model: model, nav: nav, sizes: sizes) }
                        if rows.isEmpty, !model.homeLoading, model.home.continueWatching.isEmpty {
                            PageNote(symbol: "square.stack", title: tr("Nothing to show yet"), text: tr("Install an addon with catalogs, or add a TMDB key in Settings."))
                        } else if rows.isEmpty {
                            ForEach(0..<3, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) }
                        }
                        if !model.homeLoading { ArrangeHome(model: model, nav: nav) }
                    }
                }
                .padding(.bottom, model.arranging ? 104 : 56)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .scrollIndicators(.automatic)
            .quiets(nav)
            .modifier(HomeStays(model: model))
            .modifier(TmdbTip.Asks(model: model, shown: $tip))
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty, model: model)
        .onAppear {
            Timing.mark("home painted (\(rows.count) rows, \(model.home.continueWatching.count) continue)")
            nav.lines = { [model] in ArrangeHome.lines(model) }
            nav.onDwell = { [model] id in
                if id.row == ContinueRow.row, let c = model.home.continueWatching.first(where: { $0.id == id.item }) { return model.lookAhead(SourcesRequest(title: c.title, videoId: c.videoId)) }
                guard let t = model.home.rows.first(where: { $0.id == id.row && $0.isTitles }).map(model.extras.homeMore.items)?.first(where: { $0.id == id.item }) else { return }
                model.browse?.rested(on: t)
            }
        }
    }
}

extension HomeView {
    @ViewBuilder fileprivate func again(_ sizes: CardSizes) -> some View {
        if model.homeArrangement.shows(.again) { ContinueRow(model: model, nav: nav, sizes: sizes, kind: .titles).modifier(ArrangedPart(model: model, nav: nav, part: .again)) }
        NewEpisodesRow(model: model, nav: nav, sizes: sizes)
    }

    fileprivate var hidesHero: some View {
        let hide = { [model] in model.arrangeHome { $0 = HomeArrangement.hide($0, HomeArrangement.Part.hero.rawValue, true) } }
        return Button(tr("Featured hero"), systemImage: "eye.slash", action: hide).buttonStyle(OnArtButton()).help(tr("Hide row")).reached(nav, CardID(row: HeroView.row, item: "hide"), hide)
    }
}

/// What was left part-way, each where it was left.
struct ContinueRow: View {
    let model: AppModel
    let nav: CardNav
    let sizes: CardSizes
    var kind = ContinueKind.all
    static let row = "continue"
    @Environment(\.cardLook) private var look

    private enum Entry: Identifiable, Equatable {
        case queue, left(ContinueItem)
        var id: String { if case .left(let i) = self { i.id } else { "your-queue" } }
    }

    @MainActor private static func entries(_ model: AppModel, _ kind: ContinueKind) -> [Entry] {
        (kind == .anime || kind == .shows || model.extras.lineup.state.resumeItem == nil ? [] : [.queue]) + model.continueWatching(kind).map(Entry.left)
    }
    @MainActor static func line(_ model: AppModel, _ kind: ContinueKind = .all) -> CardNav.Line { .init(row: row, items: entries(model, kind).map(\.id)) }

    var body: some View {
        let items = Self.entries(model, kind), picture = sizes.wide * 9 / 16
        // Home's own row opens its cards; those of Kids and Anime stay as they are.
        let opens = kind == .titles && look.previews && model.browse?.isKid == false ? ContinueCard.opens(sizes.wide) : nil
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: kind == .shows ? tr("Pick up where you left off") : tr("Continue Watching"))
                Strip(row: Self.row, items: items, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words, opens: opens, leaves: Self.leaves) { entry, _ in
                    nav.previews.stop()
                    if case .left(let item) = entry { model.resume(item) } else { model.extras.lineup.start() }
                } card: { entry, _, lit in
                    if case .left(let item) = entry { card(item, lit, opens) } else { queue(lit) }
                }
                .onChange(of: opens == nil ? [] : items, initial: true) { _, list in
                    nav.previews.model = model
                    nav.previews.kinds[Self.row] = .init(title: { id in list.lazy.compactMap { if case .left(let i) = $0, i.id == id { i.title } else { nil } }.first }, plays: false)
                }
                .onDisappear { if nav.previews.open?.row == Self.row { nav.previews.stop() } }
            }
            .task(id: items.map { if case .left(let i) = $0 { "\(i.id)|\(i.videoId)|\(i.offsetMs)" } else { "" } }) {
                await model.extras.continued.learn(items.compactMap { if case .left(let i) = $0 { i } else { nil } })
            }
            .id(Self.row)
            .transition(.opacity)
        } else if kind == .titles, model.browse?.isKid == false, !model.homeLoading, !model.homeAwaited {
            ContinueNothing().id(Self.row).transition(.opacity)
        }
    }

    private func queue(_ lit: Bool) -> some View {
        let desk = model.extras.lineup
        let _ = nav.clearing(CardID(row: Self.row, item: Entry.queue.id)) { desk.askClear() }
        return QueueCard(state: desk.state, width: sizes.wide, lit: lit, clear: desk.askClear)
            .panelMenu {
                Button(tr("Continue your queue"), systemImage: "play") { desk.start() }
                Button(tr("Open your queue"), systemImage: "list.bullet") { desk.open() }
                PanelRule()
                Button(tr("Clear your queue"), systemImage: "xmark") { desk.askClear() }
            }
    }

    /// Fades and shrinks where it stands; then the row closes up (`AppModel.closesUp`).
    private static let leaves = AnyTransition.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.9)).animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.42)))

    private func card(_ item: ContinueItem, _ lit: Bool, _ opens: CGFloat?) -> some View {
        let id = CardID(row: Self.row, item: item.id), facts = model.extras.continued, picture = model.continuePicture(item)
        let open = opens.flatMap { nav.previews.open == id ? ContinueCard.Open(previews: nav.previews, width: $0) : nil }
        let _ = nav.clearing(CardID(row: Self.row, item: item.id)) { model.removeFromContinue(item) }
        return ContinueCard(item: item, picture: picture, width: sizes.wide, lit: lit, fact: facts.fact(item), watcher: facts.watcher(item), open: open,
                            remove: { model.removeFromContinue(item) }, play: { model.resume(item) }, mayPlay: model.mayPlay(item),
                            more: { model.openContinued(item, from: nav.frames[id.key].map { PageOrigin(rect: $0, art: picture ?? item.title.backdrop, aspect: 9 / 16) }) })
            .panelMenu {
                Button(item.upNext == true ? tr("Play") : tr("Resume"), systemImage: "play") { model.resume(item) }.disabled(!model.mayPlay(item))
                Button(tr("Choose another source"), systemImage: "list.bullet.rectangle") { model.chooseSource(item) }.disabled(!model.mayPlay(item))
                if let b = model.browse { TitleMenu(model: model, session: b, title: item.title, plays: false) }
                PanelRule()
                Button(tr("Remove from Continue Watching"), systemImage: "xmark") { model.removeFromContinue(item) }
            }
    }
}

/// A picture going over into the page beneath it. Eased at both ends: a straight ramp shows as a line
/// where it ends.
struct HeroShade: View {
    var curve = Self.short
    var strength = 1.0
    /// For a picture that ends where its page's words begin.
    static let short: [(at: Double, dark: Double)] = [(0, 1), (0.03, 0.99), (0.08, 0.95), (0.15, 0.87), (0.24, 0.76), (0.35, 0.63), (0.48, 0.47), (0.62, 0.3), (0.76, 0.15), (0.88, 0.05), (1, 0)]

    /// For one that runs on behind the rows: dark there, clear a little way above.
    static let long: [(at: Double, dark: Double)] = [(0, 1), (0.07, 0.97), (0.14, 0.89), (0.22, 0.74), (0.3, 0.56), (0.4, 0.36), (0.52, 0.18), (0.66, 0.06), (0.8, 0)]

    var body: some View {
        LinearGradient(stops: curve.map { at, dark in
            // However faint it is asked for, its foot is the page's own colour.
            let foot = max(0, 1 - at / 0.4)
            return .init(color: Theme.canvas.opacity(dark * (strength + (1 - strength) * foot * foot)), location: at)
        }, startPoint: .bottom, endPoint: .top)
    }
}

/// A big picture shaded on the side its words are on.
struct HeroSideShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.72), location: 0), .init(color: Theme.canvas.opacity(0.3), location: 0.36), .init(color: .clear, location: 0.64)],
                       startPoint: .leading, endPoint: .trailing)
    }
}

/// How far below its own room a big picture goes, behind what follows it.
func heroDrop(_ height: CGFloat) -> CGFloat { (height * 0.3).rounded() }

extension View {
    /// Goes up more slowly than the page it is on.
    func heldBack(still: Bool) -> some View {
        let lag = still ? 0 : 0.4
        return visualEffect { picture, place in picture.offset(y: max(0, -place.frame(in: .scrollView(axis: .vertical)).minY) * lag) }
    }
}

/// A button on artwork that the arrow keys reach like a card.
struct ArtAction: View {
    let id: CardID
    let nav: CardNav
    var primary = false
    /// The keys reach this one and not another that is leaving.
    var live = true
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.compactActions) private var compact

    var body: some View {
        let _ = live ? nav.pressing(id, action) : ()
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(OnArtButton(primary: primary, lit: nav.lit(id).on))
            .help(compact && !primary ? title : "").accessibilityLabel(title)
            .onHover { nav.hover(id, $0) }
            .id(id.key)
    }
}

/// A title's logo when it has one, else its name in large type (title-plate.tsx).
struct TitlePlate: View {
    let title: TitleRef
    var logoHeight: CGFloat = 124
    var logoWidth: CGFloat = 440
    var fontSize: CGFloat = 64
    var nameWidth: CGFloat = 640
    /// The one that couldn't be had; another may come.
    @State private var failed: String?

    var body: some View {
        if let logo = title.logoArt, failed != logo {
            LogoImage(url: logo, maxWidth: logoWidth.fitted, maxHeight: logoHeight.fitted, failed: Binding(get: { failed == logo }, set: { failed = $0 ? logo : nil }))
                .id(logo)
                .transition(.opacity)
        } else {
            Text(title.name)
                .font(.system(size: fontSize.fitted, weight: .bold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: nameWidth.fitted, alignment: .leading)
                .transition(.opacity)
        }
    }
}

/// A logo fitted within its box at its own aspect; says when it couldn't be had.
struct LogoImage: View {
    let url: String
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    @Binding var failed: Bool
    @State private var image: CGImage?

    var body: some View {
        let ready = image ?? ImageCache.shared.cached(url, pixels: ImageCache.bucket(maxWidth * 2))
        Group {
            if let ready {
                let aspect = CGFloat(ready.width) / CGFloat(max(ready.height, 1))
                let w = min(maxWidth, maxHeight * aspect)
                Image(decorative: ready, scale: 1).resizable()
                    .renderingMode(LogoTone.isBlack(ready, at: url) ? .template : .original).foregroundStyle(Theme.ink)
                    .frame(width: w, height: w / aspect)
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                    .transition(.opacity)
            } else {
                Color.clear.frame(width: maxWidth, height: maxHeight)
            }
        }
        .frame(height: maxHeight, alignment: .bottomLeading)
        .task(id: url) {
            guard image == nil else { return }
            let got = await ImageCache.shared.image(url, pixels: ImageCache.bucket(maxWidth * 2))
            withAnimation(.easeOut(duration: 0.3)) {
                image = got
                if got == nil { failed = true }
            }
        }
    }
}

private struct CompactActionsKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Buttons on artwork show their pictures alone, where their words don't fit on one line.
    var compactActions: Bool {
        get { self[CompactActionsKey.self] }
        set { self[CompactActionsKey.self] = newValue }
    }
}

private struct ArtLabel: LabelStyle {
    let bare: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
            if !bare { configuration.title }
        }
    }
}

/// A button the pointer or the arrow keys are on comes a little nearer in its place, so a row of them keeps its line
/// and its gaps. (`lift` is for pictures: by its points a button would grow into its neighbours.)
private struct ButtonLift: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .compositingGroup() // the button casts the shadow, not its words
            .scaleEffect(on && !reduceMotion ? 1.04 : 1)
            .shadow(color: .black.opacity(on ? 0.35 : 0), radius: on ? 10 : 3, y: on ? 5 : 1)
            .animation(.easeOut(duration: on ? 0.18 : 0.28), value: on)
            .zIndex(on ? 1 : 0)
    }
}

extension View {
    func buttonLift(_ on: Bool) -> some View { modifier(ButtonLift(on: on)) }

    /// A glass button on artwork that lights up as one. The glass is a layer of its own that is drawn a little beside
    /// a view made larger, so it is the button's own size that grows, by room it has around it.
    /// `white`: one that is white already.
    func onArt(_ on: Bool, in shape: some InsettableShape, white: Bool = false) -> some View { modifier(OnArt(on: on, shape: shape, white: white)) }
}

private struct OnArt<S: InsettableShape>: ViewModifier {
    let on: Bool
    let shape: S
    let white: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let grown: CGFloat = on && !reduceMotion ? 2 : 0
        content
            .padding(grown)
            .background { if white { shape.fill(.white.opacity(on ? 1 : 0.92)) } else { shape.fill(.white.opacity(on ? 0.22 : 0)) } }
            .glassEffect(white ? .identity : .regular, in: shape)
            .background { shape.fill(.black.opacity(on ? 0.3 : 0)).blur(radius: 9).offset(y: 5) }
            .padding(-grown)
            .animation(.easeOut(duration: on ? 0.18 : 0.28), value: on)
            .zIndex(on ? 1 : 0)
    }
}

/// Buttons on artwork (index.css .mac-btn-onart): white with black text, or a quiet glass one.
struct OnArtButton: ButtonStyle {
    var primary = false
    /// Where the arrow keys come too, they say which one is lit; else the pointer does.
    var lit: Bool?

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, primary: primary, lit: lit) }

    private struct Face: View {
        let configuration: Configuration
        let primary: Bool
        let lit: Bool?
        @Environment(\.compactActions) private var compact
        @Environment(\.keyLit) private var keyed
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var over = false

        var body: some View {
            let on = lit ?? (over || keyed)
            configuration.label
                .font(.system(size: max(12, CGFloat(14).fitted), weight: .semibold))
                .labelStyle(ArtLabel(bare: compact && !primary))
                .padding(.horizontal, compact && !primary ? 0 : CGFloat(18).fitted)
                .frame(minWidth: compact ? CGFloat(38).fitted : nil).frame(height: CGFloat(38).fitted)
                .foregroundStyle(primary ? Color.black : Theme.ink)
                .contentShape(Capsule())
                .onArt(on, in: Capsule(), white: primary)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
                .onHover { over = $0 }
        }
    }
}
