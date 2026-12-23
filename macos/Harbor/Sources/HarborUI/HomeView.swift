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
        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth), rows = model.home.rows, hero = model.shownHero, first = model.continueLeads, series = model.seriesPlace
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 44) {
                    if viewport.width > 0 {
                        if first { again(sizes).padding(.top, 72) }
                        if hero.isEmpty { PageHeading(title: Place.home.title) } else {
                            HeroView(model: model, items: hero, height: heroHeight(viewport.height), nav: nav)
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
                                    TitleRow(model: model, session: model.browse, nav: nav, row: row.id, title: row.title, addon: row.addon, items: row.items, ranked: row.ranked == true, sizes: sizes, first: i < 2)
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
                guard let t = model.home.rows.first(where: { $0.id == id.row && $0.isTitles })?.items.first(where: { $0.id == id.item }) else { return }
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
        } else if kind == .titles, model.browse?.isKid == false, !model.homeLoading {
            ContinueNothing(model: model, nav: nav).id(Self.row).transition(.opacity)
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

/// The top of Home: a title's backdrop, its logo, a line about it and Play. Changes every 13 seconds.
struct HeroView: View {
    let model: AppModel
    let items: [TitleRef]
    let height: CGFloat
    let nav: CardNav
    @State private var index = 0
    /// What is left of the slide's time: it stands still while its trailer plays.
    @State private var left = Self.period
    @State private var trailer = BackdropTrailer()

    static let row = "hero"
    static let buttons = ["play", "info"]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cardLook) private var look
    private static let period = 13.0

    var body: some View {
        let item = items[min(index, items.count - 1)]
        ZStack(alignment: .bottomLeading) {
            ZStack {
                RemoteImage(heroArt(item.backdrop, full: look.fullHero), width: look.fullHero ? 1920 : 1280, height: height)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                    .id(item.id)
                    .transition(.opacity)
                BackdropReel(trailer: trailer).frame(height: height)
                HeroShade(strength: look.heroShadow)
            }
            .frame(height: height)
            .clipped()
            .underSidebar()
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.85), location: 0), .init(color: Theme.canvas.opacity(0.35), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .opacity(look.heroShadow)
                .underSidebar()
            VStack(alignment: .leading, spacing: CGFloat(18).fitted) {
                TitlePlate(title: item, logoHeight: 120, logoWidth: 460, fontSize: 60).padding(.trailing, Theme.pageInset)
                if let d = item.description, !d.isEmpty {
                    Text(d)
                        .font(.system(size: max(13, CGFloat(16).fitted)))
                        .foregroundStyle(Theme.ink.opacity(0.86))
                        .lineLimit(3)
                        .frame(maxWidth: CGFloat(560).fitted, alignment: .leading)
                        .padding(.trailing, Theme.pageInset)
                }
                HStack(spacing: 12) {
                    ArtAction(id: CardID(row: Self.row, item: "play"), nav: nav, primary: true, title: model.playWord(item), symbol: "play.fill") { model.playTitle(item) }
                    ArtAction(id: CardID(row: Self.row, item: "info"), nav: nav, title: tr("More info"), symbol: "info.circle") { model.open(item) }
                }
                .onHover { trailer.held = $0 }
                .padding(.top, 6)
            }
            .id(item.id)
            .transition(.opacity)
            .padding(.leading, Theme.pageInset)
            .padding(.bottom, 36)
        }
        .frame(height: height)
        // A hairline of artwork shows along the bottom edge otherwise; cover it.
        .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1).allowsHitTesting(false) }
        .animation(reduceMotion ? Motion.reduced : .easeInOut(duration: 0.8), value: index)
        .overlay(alignment: .bottomTrailing) {
            TrailerSoundButton(model: model, trailer: trailer, title: item, place: .home).padding(.trailing, 24).padding(.bottom, 20)
        }
        .runsTrailer(trailer, .home, model: model, title: item, wanted: model.settings?["heroTrailers"]?.bool == true && inFront)
        .task(id: items.map(\.id)) { ImageCache.shared.prefetch(items.compactMap { heroArt($0.backdrop, full: look.fullHero) }, pixels: ImageCache.bucket((look.fullHero ? 1920 : 1280) * 2)) }
        .task(id: Turn(index: index, still: trailer.showing || !inFront)) {
            guard !(trailer.showing || !inFront), items.count > 1 else { return }
            let began = Date()
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled else { left = max(1, left - Date().timeIntervalSince(began)); return }
            left = Self.period
            trailer.reel.close()
            index = (index + 1) % items.count
        }
    }

    private struct Turn: Equatable { var index: Int; var still: Bool }
    private var inFront: Bool { model.pages.isEmpty && !model.playerCovers && model.trailer == nil && model.phase == .main }
}

/// A picture going over into the page beneath it. Eased at both ends: a straight ramp shows as a line
/// where it ends.
struct HeroShade: View {
    var strength = 1.0
    private static let curve: [(at: Double, dark: Double)] = [(0, 1), (0.03, 0.99), (0.08, 0.95), (0.15, 0.87), (0.24, 0.76), (0.35, 0.63), (0.48, 0.47), (0.62, 0.3), (0.76, 0.15), (0.88, 0.05), (1, 0)]

    var body: some View {
        LinearGradient(stops: Self.curve.map { at, dark in
            // However faint it is asked for, its foot is the page's own colour.
            let foot = max(0, 1 - at / 0.4)
            return .init(color: Theme.canvas.opacity(dark * (strength + (1 - strength) * foot * foot)), location: at)
        }, startPoint: .bottom, endPoint: .top)
    }
}

/// A button on artwork that the arrow keys reach like a card.
struct ArtAction: View {
    let id: CardID
    let nav: CardNav
    var primary = false
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.compactActions) private var compact

    var body: some View {
        let _ = nav.pressing(id, action)
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(OnArtButton(primary: primary))
            .help(compact && !primary ? title : "").accessibilityLabel(title)
            .compositingGroup() // the button casts the shadow, not its words
            .lift(nav.lit(id).on, width: 160)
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
                .frame(maxWidth: CGFloat(640).fitted, alignment: .leading)
                .transition(.opacity)
        }
    }
}

/// Whether a logo is black lettering and nothing else, which can't be read on dark artwork.
@MainActor
enum LogoTone {
    private static var known: [String: Bool] = [:]

    static func isBlack(_ image: CGImage, at url: String) -> Bool {
        if let k = known[url] { return k }
        let black = isBlack(image)
        known[url] = black
        return black
    }

    /// Any colour or light part that is more than a speck means it was drawn to be seen as it is.
    nonisolated static func isBlack(_ image: CGImage) -> Bool {
        let w = 64, h = max(1, min(64, 64 * image.height / max(image.width, 1)))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return false }
        var solid = 0, dark = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] >= 128 {
            solid += 1
            // Premultiplied: against its own opacity.
            if Int(max(px[i], px[i + 1], px[i + 2])) * 100 < Int(px[i + 3]) * 22 { dark += 1 }
        }
        return solid > 0 && dark * 100 >= solid * 97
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

/// Buttons on artwork (index.css .mac-btn-onart): white with black text, or a quiet glass one.
struct OnArtButton: ButtonStyle {
    var primary = false
    @Environment(\.compactActions) private var compact
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: max(12, CGFloat(14).fitted), weight: .semibold))
            .labelStyle(ArtLabel(bare: compact && !primary))
            .padding(.horizontal, compact && !primary ? 0 : CGFloat(18).fitted)
            .frame(minWidth: compact ? CGFloat(38).fitted : nil).frame(height: CGFloat(38).fitted)
            .foregroundStyle(primary ? Color.black : Theme.ink)
            .background { if primary { Capsule().fill(.white.opacity(configuration.isPressed ? 0.8 : hovering ? 0.92 : 1)) } }
            // On the label itself: a container of several lifts the glass above what it is only the background of.
            .glassEffect(primary ? .identity : .regular.interactive(), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}
