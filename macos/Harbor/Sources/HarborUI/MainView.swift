import HarborKit
import SwiftUI

/// The window's width, which every row sizes its cards from.
private struct WindowWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 1280 }
extension EnvironmentValues {
    var windowWidth: CGFloat {
        get { self[WindowWidthKey.self] }
        set { self[WindowWidthKey.self] = newValue }
    }
}

/// The signed-in app: the sidebar, the place it picks, and the pages laid over that place.
struct MainView: View {
    let model: AppModel
    @State private var frames = FrameBook()
    @State private var columns: NavigationSplitViewVisibility = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
                // Only the toggle goes while something plays: the window buttons stay with the player.
                .toolbar(removing: model.playerCovers || model.trailer != nil ? .sidebarToggle : nil)
        } detail: {
            // A reader, so nothing on a page can push the split view about: pages are given the
            // detail's size and never ask for one.
            GeometryReader { geo in
                let container = geo.frame(in: .global)
                ZStack(alignment: .topLeading) {
                    PlaceView(model: model, frames: frames)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(model.pages.isEmpty)
                        // A page's last row of pixels lets the one below through; cover it.
                        .overlay(alignment: .bottom) {
                            Theme.canvas.frame(height: 3).opacity(model.pages.isEmpty ? 0 : 1).allowsHitTesting(false)
                        }
                    ForEach(Array(model.pages.enumerated()), id: \.element.id) { i, entry in
                        page(entry, top: i == model.pages.count - 1)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .zIndex(Double(i + 1))
                            .transition(transition(entry, container: container))
                            .allowsHitTesting(i == model.pages.count - 1)
                    }
                }
            }
            .background(Theme.canvas)
            .clipped()
            .ignoresSafeArea(.container, edges: .top)
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar {
                if !model.playerCovers, model.trailer == nil, PartyButton.shown(model.extras.party) {
                    ToolbarSpacer(.flexible)
                    ToolbarItem(placement: .primaryAction) { PartyButton(party: model.extras.party) }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder private func page(_ entry: PageEntry, top: Bool) -> some View {
        switch entry.page {
        case .title(let ref): TitleView(model: model, ref: ref, active: top)
        case .sources(let request): SourcesView(model: model, request: request, active: top)
        }
    }

    private func transition(_ entry: PageEntry, container: CGRect) -> AnyTransition {
        if reduceMotion { return .opacity }
        switch entry.page {
        case .title(let ref):
            guard let origin = entry.origin, container.width > 0 else {
                return .opacity.combined(with: .scale(scale: 0.97))
            }
            return .modifier(
                active: ZoomFromCard(progress: 0, origin: origin, container: container, art: ref.poster),
                identity: ZoomFromCard(progress: 1, origin: origin, container: container, art: ref.poster))
        case .sources:
            return .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                               removal: .move(edge: .trailing).combined(with: .opacity))
        }
    }
}

/// A page growing out of the card that was pressed, and shrinking back into it. One rectangle goes
/// from the card's place to the window's; the page is scaled to its width, and the card's own
/// picture fills it at first and fades as the page takes over.
struct ZoomFromCard: ViewModifier, Animatable {
    var progress: Double
    let origin: CGRect
    let container: CGRect
    let art: String?
    @Environment(\.layoutDirection) private var direction

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = progress
        let full = container.size
        // The poster alone: the card's frame has its words under the picture too.
        let start = CGRect(x: origin.minX - container.minX, y: origin.minY - container.minY,
                           width: origin.width, height: origin.width * 1.5)
        let width = start.width + (full.width - start.width) * p
        let height = start.height + (full.height - start.height) * p
        content
            .environment(\.layoutDirection, direction)
            .frame(width: full.width, height: full.height)
            .scaleEffect(max(width / max(full.width, 1), 0.01), anchor: .topLeading)
            .frame(width: width, height: height, alignment: .topLeading)
            .background(Theme.canvas)
            .overlay {
                if p < 1 {
                    RemoteImage(art, width: start.width, height: start.height)
                        .scaleEffect(max(width / max(start.width, 1), height / max(start.height, 1)))
                        .frame(width: width, height: height)
                        .opacity(max(0, min(1, 1.15 - p * 2.4)))
                        .allowsHitTesting(false)
                }
            }
            .clipShape(.rect(cornerRadius: Theme.cardRadius * (1 - p), style: .continuous))
            .shadow(color: .black.opacity(0.5 * (1 - p)), radius: 20, y: 12)
            .offset(x: start.minX * (1 - p), y: start.minY * (1 - p))
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .environment(\.layoutDirection, .leftToRight) // the rectangles are measured from the left
    }
}

extension View {
    /// The page on top has the keyboard: when it opens, when what covered it closes, and when the
    /// player over it goes.
    func holdsKeys(_ focused: FocusState<Bool>.Binding, when active: Bool, model: AppModel) -> some View {
        modifier(HoldsKeys(focused: focused, active: active, playing: model.playerCovers))
    }
}

extension View {
    /// Left and right as steps through a row, which runs from the right in Arabic.
    func onSideKeys(_ step: @escaping (Int) -> KeyPress.Result) -> some View { modifier(SideKeys(step: step)) }
}

private struct SideKeys: ViewModifier {
    let step: (Int) -> KeyPress.Result
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        let next = direction == .rightToLeft ? -1 : 1
        content
            .onKeyPress(.leftArrow) { step(-next) }
            .onKeyPress(.rightArrow) { step(next) }
    }
}

private struct HoldsKeys: ViewModifier {
    let focused: FocusState<Bool>.Binding
    let active: Bool
    let playing: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused(focused)
            // Again on the next turns: a view still on its way out keeps the keyboard until it has gone.
            .task(id: active && !playing) {
                guard active && !playing else { return }
                focused.wrappedValue = true
                for wait in [60, 300] {
                    guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
                    if !focused.wrappedValue { focused.wrappedValue = true }
                }
            }
    }
}

// MARK: Sidebar

struct Sidebar: View {
    let model: AppModel

    var body: some View {
        List(selection: Binding<Place?>(
            get: { model.place },
            set: { if let p = $0 { model.backToPlace(p) } })
        ) {
            Section {
                ForEach(Place.allCases.filter { $0 != .downloads || model.canDownload }) { p in
                    Label {
                        Text(p.title)
                    } icon: {
                        Image(systemName: p.symbol)
                            .foregroundStyle(Color(.sRGB, red: 86 / 255, green: 107 / 255, blue: 118 / 255))
                    }
                    .badge(p == .downloads ? model.extras.downloads.activeCount : 0)
                    .tag(p)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) { foot }
    }

    private var foot: some View {
        HStack(spacing: 8) {
            if let p = model.active {
                Menu {
                    Button(tr("Switch profile"), systemImage: "person.2", action: model.switchProfile)
                    Divider()
                    Button(tr("Sign out"), systemImage: "rectangle.portrait.and.arrow.right") {
                        Task { await model.signOut() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Avatar(profile: p, size: 26)
                        Text(p.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: Places

struct PlaceView: View {
    let model: AppModel
    let frames: FrameBook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch model.place {
            case .home: HomeView(model: model, frames: frames, rows: model.home.rows, hero: true, withContinue: true)
            case .movies: HomeView(model: model, frames: frames, rows: model.rows(for: .movies), hero: false, heading: Place.movies.title)
            case .shows: HomeView(model: model, frames: frames, rows: model.rows(for: .shows), hero: false, heading: Place.shows.title)
            case .library:
                HomeView(model: model, frames: frames,
                         rows: model.home.saved.isEmpty ? [] : [ShelfRow(id: "saved", title: tr("Watchlist"), type: "", items: model.home.saved)],
                         heading: Place.library.title, withContinue: true,
                         empty: tr("Nothing saved yet. Add a title from any details page."))
            case .downloads: DownloadsView(model: model, center: model.extras.downloads)
            }
        }
        .id(model.place)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
    }
}
