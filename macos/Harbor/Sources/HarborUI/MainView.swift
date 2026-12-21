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
    @State private var container: CGRect = .zero
    @State private var columns: NavigationSplitViewVisibility = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
        } detail: {
            ZStack {
                PlaceView(model: model, frames: frames)
                    .allowsHitTesting(model.pages.isEmpty)
                ForEach(Array(model.pages.enumerated()), id: \.element.id) { i, entry in
                    page(entry, top: i == model.pages.count - 1)
                        .zIndex(Double(i + 1))
                        .transition(transition(entry))
                        .allowsHitTesting(i == model.pages.count - 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas)
            .clipped()
            .ignoresSafeArea(.container, edges: .top)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { container = $0 }
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder private func page(_ entry: PageEntry, top: Bool) -> some View {
        switch entry.page {
        case .title(let ref): TitleView(model: model, ref: ref, active: top)
        case .sources(let request): SourcesView(model: model, request: request, active: top)
        }
    }

    private func transition(_ entry: PageEntry) -> AnyTransition {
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

/// A page growing out of the card that was pressed, and shrinking back into it: the page is drawn
/// whole, scaled down to the card's width at its place, clipped to the card's shape, with the
/// card's own picture over it that fades as the page takes the window.
struct ZoomFromCard: ViewModifier, Animatable {
    var progress: Double
    let origin: CGRect
    let container: CGRect
    let art: String?

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = progress
        let full = container.size
        let start = origin.offsetBy(dx: -container.minX, dy: -container.minY)
        let x = start.minX * (1 - p)
        let y = start.minY * (1 - p)
        let width = start.width + (full.width - start.width) * p
        let height = start.height + (full.height - start.height) * p
        let scale = max(width / max(full.width, 1), 0.01)
        let radius = Theme.cardRadius * (1 - p) / scale
        content
            .frame(width: full.width, height: full.height)
            .overlay(alignment: .top) {
                RemoteImage(art, width: start.width, height: start.height)
                    .frame(width: full.width, height: height / scale)
                    .clipped()
                    .opacity(max(0, 1 - p * 1.8))
                    .allowsHitTesting(false)
            }
            .mask(alignment: .top) {
                RoundedRectangle(cornerRadius: radius, style: .continuous).frame(height: height / scale)
            }
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: x, y: y)
            .shadow(color: .black.opacity(0.5 * (1 - p)), radius: 20, y: 12)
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
                ForEach(Place.allCases) { p in
                    Label {
                        Text(p.title)
                    } icon: {
                        Image(systemName: p.symbol)
                            .foregroundStyle(Color(.sRGB, red: 86 / 255, green: 107 / 255, blue: 118 / 255))
                    }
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
                    Button(String(localized: "Switch profile"), systemImage: "person.2", action: model.switchProfile)
                    Divider()
                    Button(String(localized: "Sign out"), systemImage: "rectangle.portrait.and.arrow.right") {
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
                         rows: model.home.saved.isEmpty ? [] : [ShelfRow(id: "saved", title: String(localized: "Watchlist"), type: "", items: model.home.saved)],
                         heading: Place.library.title, withContinue: true,
                         empty: String(localized: "What you watch and save shows up here."))
            }
        }
        .id(model.place)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
    }
}
