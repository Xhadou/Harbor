import HarborKit
import SwiftUI

/// Home (and Movies and Shows, which are its rows of one kind): the hero, Continue Watching, then
/// the addons' catalogues. Arrow keys move between cards, Return opens one.
struct HomeView: View {
    let model: AppModel
    let frames: FrameBook
    let rows: [ShelfRow]
    var hero = false
    var heading: String?
    /// Continue Watching above the rows: Home and My Library.
    var withContinue = false
    var empty = tr("Nothing to show yet")

    @State private var focus: CardID?
    @State private var byKeys = false
    @State private var lastKey = Date.distantPast
    @State private var viewport: CGSize = .zero
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth

    private static let continueRow = "continue"

    private var showsContinue: Bool { withContinue && !model.home.continueWatching.isEmpty }

    /// Every row's card ids, top to bottom, for the arrow keys.
    private var grid: [(row: String, items: [String])] {
        var out: [(String, [String])] = []
        if showsContinue { out.append((Self.continueRow, model.home.continueWatching.map(\.id))) }
        for r in rows { out.append((r.id, r.items.map(\.id))) }
        return out
    }

    var body: some View {
        let available = max(viewport.width - Theme.pageInset, 300)
        let poster = RowFit.fit(available: available, min: RowFit.posterMin, windowWidth: windowWidth).cell
        let wide = RowFit.fit(available: available, min: 260, windowWidth: windowWidth).cell
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 44) {
                    if hero, !model.home.hero.isEmpty {
                        HeroView(model: model, items: model.home.hero, height: max(560, viewport.height * 0.74).rounded())
                            .padding(.bottom, -8)
                    } else {
                        Text(heading ?? Place.home.title)
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .padding(.leading, Theme.pageInset)
                            .padding(.top, 64)
                    }
                    if showsContinue {
                        ShelfRowView(
                            rowId: Self.continueRow, title: tr("Continue Watching"), items: model.home.continueWatching,
                            cell: wide, focus: focus, frames: frames, onHover: hover,
                            onPress: { item, _ in model.resume(item) },
                            card: { item, lit in ContinueCard(item: item, width: wide, lit: lit) })
                        .id(Self.continueRow)
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                        ShelfRowView(
                            rowId: row.id, title: row.title, addon: row.addon, items: row.items, cell: poster, focus: focus,
                            frames: frames, onHover: hover,
                            onPress: { item, id in model.open(item, from: frames[id.key]) },
                            card: { item, lit in PosterCard(title: item, width: poster, lit: lit, watched: model.watchedFilms.contains(item.id)) })
                        .id(row.id)
                        .onAppear { prefetch(after: i, width: poster) }
                    }
                    if rows.isEmpty && !model.homeLoading && !showsContinue {
                        Text(empty)
                            .font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                            .padding(.leading, Theme.pageInset)
                    }
                }
                .padding(.bottom, 56)
            }
            .scrollIndicators(.automatic)
            .onChange(of: focus) { _, id in
                // Only the keyboard scrolls: a card under the pointer is already in view.
                guard let id, byKeys else { return }
                // The row first, in the page's scroll; then the card, in the row's own. One
                // scrollTo only moves the scroll view nearest the target, so both are needed.
                withAnimation(Motion.quick) {
                    proxy.scrollTo(id.row, anchor: .center)
                    proxy.scrollTo(id.key)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .task(id: focus) {
            // The backdrop of a card that is stayed on, so its page opens with the picture there.
            guard let f = focus, (try? await Task.sleep(for: .milliseconds(200))) != nil,
                  let url = rows.first(where: { $0.id == f.row })?.items.first(where: { $0.id == f.item })?.backdrop else { return }
            ImageCache.shared.prefetch([url], pixels: ImageCache.bucket(TitleView.backdropWidth * 2))
        }
        .holdsKeys($focused, when: model.pages.isEmpty && !model.center.isOpen, model: model)
        .onAppear {
            Timing.mark("home painted (\(rows.count) rows, \(model.home.continueWatching.count) continue)")
        }
        .onSideKeys { move(dx: $0, dy: 0) }
        .onKeyPress(.upArrow) { move(dx: 0, dy: -1) }
        .onKeyPress(.downArrow) { move(dx: 0, dy: 1) }
        .onKeyPress(.return) { press() }
    }

    private func hover(_ id: CardID?) {
        // Cards sliding under a still pointer while the keys scroll the page aren't a hover.
        if Date().timeIntervalSince(lastKey) < 0.8 { return }
        byKeys = false
        if let id { focus = id } else if focus != nil { focus = nil }
    }

    private func move(dx: Int, dy: Int) -> KeyPress.Result {
        let g = grid
        guard !g.isEmpty else { return .ignored }
        byKeys = true
        lastKey = Date()
        guard let f = focus, let r = g.firstIndex(where: { $0.row == f.row }), let c = g[r].items.firstIndex(of: f.item) else {
            focus = CardID(row: g[0].row, item: g[0].items[0])
            return .handled
        }
        let row = min(max(r + dy, 0), g.count - 1)
        let col = min(max((dy == 0 ? c + dx : c), 0), g[row].items.count - 1)
        focus = CardID(row: g[row].row, item: g[row].items[col])
        return .handled
    }

    private func press() -> KeyPress.Result {
        guard let f = focus else { return .ignored }
        if f.row == Self.continueRow, let item = model.home.continueWatching.first(where: { $0.id == f.item }) {
            model.resume(item)
        } else if let row = rows.first(where: { $0.id == f.row }), let item = row.items.first(where: { $0.id == f.item }) {
            model.open(item, from: frames[f.key])
        }
        return .handled
    }

    /// The next row's first posters, decoded before it scrolls in.
    private func prefetch(after i: Int, width: CGFloat) {
        guard rows.indices.contains(i + 1) else { return }
        let urls = rows[i + 1].items.prefix(10).compactMap(\.poster)
        ImageCache.shared.prefetch(urls, pixels: ImageCache.bucket(width * 1.5 * 2))
    }
}

/// The top of Home: a title's backdrop, its logo, a line about it and Play. Changes every 13 seconds.
struct HeroView: View {
    let model: AppModel
    let items: [TitleRef]
    let height: CGFloat
    @State private var index = 0
    /// What is left of the slide's time: it stands still while its trailer plays.
    @State private var left = Self.period
    @State private var trailer = BackdropTrailer()
    @State private var visible = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let period = 13.0

    var body: some View {
        let item = items[min(index, items.count - 1)]
        ZStack(alignment: .bottomLeading) {
            ZStack {
                RemoteImage(item.backdrop, width: 1600, height: height)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                    .id(item.id)
                    .transition(.opacity)
                BackdropReel(trailer: trailer).frame(height: height)
                // Inside the extension so the bottom edge is pure canvas: no stray line of
                // artwork where the hero meets the rows, under the sidebar too.
                LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas, location: 0.03),
                                       .init(color: Theme.canvas.opacity(0.55), location: 0.45), .init(color: .clear, location: 1)],
                               startPoint: .bottom, endPoint: .top)
            }
            .frame(height: height)
            .clipped()
            // Mirrors the artwork under the floating sidebar, as macOS 26 apps do.
            .backgroundExtensionEffect()
            LinearGradient(stops: [.init(color: Theme.canvas.opacity(0.85), location: 0), .init(color: Theme.canvas.opacity(0.35), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 18) {
                TitlePlate(title: item, logoHeight: 120, logoWidth: 460, fontSize: 60)
                if let d = item.description, !d.isEmpty {
                    Text(d)
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.ink.opacity(0.86))
                        .lineLimit(3)
                        .frame(maxWidth: 560, alignment: .leading)
                }
                HStack(spacing: 12) {
                    Button {
                        if item.isMovie {
                            model.launch(SourcesRequest(title: item, videoId: item.id))
                        } else {
                            model.open(item)
                        }
                    } label: {
                        Label(tr("Play"), systemImage: "play.fill")
                    }
                    .buttonStyle(OnArtButton(primary: true))
                    Button {
                        model.open(item)
                    } label: {
                        Label(tr("More info"), systemImage: "info.circle")
                    }
                    .buttonStyle(OnArtButton())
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
            TrailerSoundButton(model: model, trailer: trailer, title: item, place: .home).padding(.trailing, Theme.pageInset).padding(.bottom, 36)
        }
        .onGeometryChange(for: Double.self) { heroShare($0) } action: { visible = $0 }
        .runsTrailer(trailer, .home, model: model, title: item, wanted: model.settings?["heroTrailers"]?.bool == true && inFront, visible: visible)
        .task(id: items.map(\.id)) { ImageCache.shared.prefetch(items.compactMap(\.backdrop), pixels: ImageCache.bucket(height * 2)) }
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

/// A title's logo when it has one, else its name in large type (title-plate.tsx).
struct TitlePlate: View {
    let title: TitleRef
    var logoHeight: CGFloat = 124
    var logoWidth: CGFloat = 440
    var fontSize: CGFloat = 64
    @State private var logoFailed = false

    var body: some View {
        if let logo = title.logoArt, !logoFailed {
            LogoImage(url: logo, maxWidth: logoWidth, maxHeight: logoHeight, failed: $logoFailed)
        } else {
            Text(title.name)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 640, alignment: .leading)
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
                Image(decorative: ready, scale: 1).resizable().frame(width: w, height: w / aspect)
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

/// Buttons on artwork (index.css .mac-btn-onart): white with black text, or a quiet glass one.
struct OnArtButton: ButtonStyle {
    var primary = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 18)
            .frame(height: 38)
            .foregroundStyle(primary ? Color.black : Theme.ink)
            .background {
                if primary {
                    Capsule().fill(.white.opacity(configuration.isPressed ? 0.8 : hovering ? 0.92 : 1))
                } else {
                    Capsule().fill(.clear).glassEffect(.regular.interactive(), in: .capsule)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}
