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
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var detail: CGRect = .zero
    /// The sidebar went for want of room, and comes back with it.
    @State private var tucked = false
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var narrow: Bool { windowWidth < 1000 }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            // A new language writes each column anew, never the split view itself: two of those at
            // once leave the sidebar under the window's buttons.
            SidebarColumn(model: model)
                .id(model.language)
                // Only the toggle goes while something plays: the window buttons stay with the player.
                .toolbar(removing: model.playerCovers || model.trailer != nil ? .sidebarToggle : nil)
                // Something always stands in the toolbar: empty, it is 20 points lower, the window's
                // buttons move, and SwiftUI makes the window taller when it comes back.
                .toolbar {
                    ToolbarItem(placement: .navigation) { Color.clear.frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true) }
                        .sharedBackgroundVisibility(.hidden)
                }
                .navigationSplitViewColumnWidth(min: narrow ? 184 : 220, ideal: 240, max: narrow ? 200 : 300)
        } detail: {
            // A reader, so nothing on a page can push the split view about: pages are given the
            // detail's size and never ask for one.
            GeometryReader { geo in
                let container = geo.frame(in: .global)
                ZStack(alignment: .topLeading) {
                    PlaceView(model: model)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(model.pages.isEmpty && !model.center.isOpen)
                        .accessibilityHidden(!model.pages.isEmpty)
                        .environment(\.artLive, model.pages.count < 2)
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
                            .accessibilityHidden(i != model.pages.count - 1)
                            // The one under the top keeps its pictures for the way back; those further
                            // down get theirs again when they are next.
                            .environment(\.artLive, i >= model.pages.count - 2)
                    }
                }
                .id(model.language)
                .onChange(of: geo.size.width, initial: true) { _, w in PageFit.shared.set(width: w) }
            }
            // What asks over the page has the keys to itself.
            .disabled(model.desk.dialog != nil)
            .accessibilityHidden(model.desk.dialog != nil || model.center.isOpen)
            .background(Theme.canvas)
            .clipped()
            .background { WindowFrame { detail = $0 } }
            .ignoresSafeArea(.container, edges: .top)
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .overlay(alignment: .bottomTrailing) { if model.active?.kid != true { RecordingPill(recorder: model.extras.liveDesk.recorder) } }
            .overlay(alignment: .bottomTrailing) {
                QueuePill(model: model).padding(.trailing, 24).padding(.bottom, model.extras.liveDesk.recorder.all.isEmpty ? 24 : 72)
            }
            .overlay(alignment: .bottom) { if let s = model.saying, model.desk.dialog == nil { SayingView(saying: s).id(s.id) } }
            .modifier(SearchBox(model: model))
            .modifier(CollectionSheets(model: model)).modifier(AddonSheets(model: model))
        }
        .navigationSplitViewStyle(.balanced)
        // What fills the window hides the sidebar. Too narrow for both, the page has the window; Settings has its pages in the sidebar and keeps it.
        .onChange(of: model.wide || (windowWidth < 840 && windowWidth > 0 && !model.center.isOpen), initial: true) { _, hide in
            if hide { if columns != .detailOnly { tucked = true; withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { columns = .detailOnly } } }
            else if tucked { tucked = false; withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { columns = .all } }
        }
        .overlay { SettingsLayer(model: model, detail: detail).id(model.language) }
        .overlay { SettingsPinGate(model: model) }
        .overlay { DeskLayer(desk: model.desk, saying: model.saying).id(model.language) }
        .environment(\.localArt, model.browse?.localArt)
        .modifier(CardsInEffect(model: model))
    }

    @ViewBuilder private func page(_ entry: PageEntry, top: Bool) -> some View {
        switch entry.page {
        case .title(let ref): TitleView(model: model, ref: ref, active: top && !model.center.isOpen)
        case .sources(let request) where !request.season.isEmpty: SeasonDownloadView(model: model, request: request, active: top && !model.center.isOpen)
        case .sources(let request) where model.showsTable(request): PickerPage(model: model, request: request, active: top && !model.center.isOpen)
        case .sources(let request): SourcesView(model: model, request: request, active: top && !model.center.isOpen)
        default: if let b = model.browse { BrowsePageView(model: model, session: b, page: entry.page, active: top && !model.center.isOpen) }
        }
    }

    private func transition(_ entry: PageEntry, container: CGRect) -> AnyTransition {
        if reduceMotion { return .opacity }
        switch entry.page {
        case .search: return .opacity.combined(with: .offset(y: -14))
        case .title, .list, .person, .people, .saga, .collection, .queue, .facts, .curated, .award, .brands, .service, .stats, .addon, .addonOrder, .group, .groupList, .episode:
            guard let origin = entry.origin, container.width > 0 else {
                return .opacity.combined(with: .scale(scale: 0.97))
            }
            return .modifier(
                active: ZoomFromCard(progress: 0, origin: origin, container: container),
                identity: ZoomFromCard(progress: 1, origin: origin, container: container))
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
    let origin: PageOrigin
    let container: CGRect
    @Environment(\.layoutDirection) private var direction

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = progress
        let full = container.size
        // The picture alone: the card's frame has its words under it too.
        let start = CGRect(x: origin.rect.minX - container.minX, y: origin.rect.minY - container.minY,
                           width: origin.rect.width, height: origin.rect.width * origin.aspect)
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
                    CardPicture(origin.art, width: start.width, height: start.height, anchor: origin.round ? .top : .center, atOnce: true)
                        .frame(width: start.width, height: start.height)
                        .scaleEffect(max(width / max(start.width, 1), height / max(start.height, 1)))
                        .frame(width: width, height: height)
                        .opacity(max(0, min(1, 1.15 - p * 2.4)))
                        .allowsHitTesting(false)
                }
            }
            .clipShape(.rect(cornerRadius: (origin.round ? start.width / 2 : Theme.cardRadius) * (1 - p), style: .continuous))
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
        modifier(HoldsKeys(focused: focused, active: active, model: model))
    }
}

extension EnvironmentValues {
    /// This stands over the player, and has the keys while it does.
    @Entry var overPlayer = false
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
    let model: AppModel
    @Environment(\.overPlayer) private var over

    func body(content: Content) -> some View {
        let playing = (!over && (model.playerCovers || model.peerQuestion != nil)) || model.desk.dialog != nil
        content
            .focusable(active)
            .focusEffectDisabled()
            .focused(focused)
            .task(id: active && !playing) {
                guard active && !playing else { return }
                // Asked anew each time: a page on its way out runs on, and would take the player's keys.
                await claimKeys(focused, unless: { (!over && (model.playerCovers || model.peerQuestion != nil)) || model.desk.dialog != nil })
            }
    }
}

/// Asks for the keyboard now and on the next turns: a view on its way out keeps it until it has gone.
@MainActor func claimKeys(_ focused: FocusState<Bool>.Binding, unless busy: () -> Bool = { false }) async {
    for wait in [0, 60, 300, 700] {
        guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
        if !focused.wrappedValue, !busy() { focused.wrappedValue = true }
    }
}

// MARK: Sidebar

/// The app's places, or Settings' pages while it is open.
private struct SidebarColumn: View {
    let model: AppModel

    var body: some View {
        let open = model.center.isOpen
        ZStack {
            Sidebar(model: model).opacity(open ? 0 : 1).allowsHitTesting(!open).disabled(open).accessibilityHidden(open)
            if open { SettingsSidebar(model: model).transition(.opacity) }
        }
        // What asks over the page has the keys to itself: letters typed would otherwise pick a place here.
        .disabled(model.center.dialog != nil || model.desk.dialog != nil)
        // Said again here: what hides the whole window doesn't reach a split view's sidebar.
        .accessibilityHidden(model.covered || model.desk.dialog != nil)
        .frame(minWidth: 184, maxWidth: .infinity)
    }
}

struct Sidebar: View {
    let model: AppModel

    var body: some View {
        // The foot stays while Settings is open, as Settings shrinks back into its button. The list
        // goes, because Tab finds a hidden one.
        ZStack {
            Color.clear
            if !model.center.isOpen { list.transition(.opacity) }
        }
        .safeAreaInset(edge: .bottom) { foot }
    }

    private var list: some View {
        List(selection: Binding<Place?>(
            get: { model.place },
            set: { if let p = $0 { model.backToPlace(p) } })
        ) {
            ForEach(model.sidebar.groups, id: \.group) { group in
                Section {
                    ForEach(group.entries) { e in
                        Label {
                            Text(e.title)
                        } icon: {
                            PlaceIcon(place: e.place).foregroundStyle(Color(.sRGB, red: 86 / 255, green: 107 / 255, blue: 118 / 255))
                        }
                        .badge(e.place == .downloads ? model.extras.downloads.activeCount : e.place == .calendar ? model.extras.reminders.unseen.count : 0)
                        .quietSelection()
                        .tag(e.place)
                    }
                } header: { if let t = group.group.title { Text(t) } }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private var foot: some View {
        HStack(spacing: 8) {
            if let p = model.active {
                Menu {
                    Button(tr("Switch profile"), systemImage: "person.2", action: model.switchProfile)
                    if !p.kid {
                        Divider()
                        Button(tr("Sign out"), systemImage: "rectangle.portrait.and.arrow.right") {
                            Task { await model.signOut() }
                        }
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
            if model.active?.kid != true {
                NoticeBell(desk: model.extras.notices)
                Button(action: model.toggleSettings) {
                    Image(systemName: "gearshape").font(.system(size: 15)).foregroundStyle(Theme.inkMuted)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("Settings"))
                .accessibilityLabel(tr("Settings"))
                .background { WindowFrame { model.center.button = $0 } }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: Places

struct PlaceView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch model.place {
            case .home: HomeView(model: model)
            case .discover, .movies, .shows, .anime, .kids: FeedPage(model: model, place: model.place)
            case .vod: if let l = model.extras.live { PlaylistFilmsPage(model: model, live: l, shelf: l.films).id(l.profile.syncId) }
            case .live: if let l = model.extras.live { LivePage(model: model, live: l, browse: l.page).id(l.profile.syncId) }
            case .library: if let b = model.browse { LibraryPage(model: model, session: b) }
            case .collections: if let b = model.browse { CollectionsPage(model: model, session: b) }
            case .downloads: DownloadsView(model: model, center: model.extras.downloads)
            case .calendar: if let b = model.browse { CalendarPage(model: model, session: b) }
            case .catalogs: CataloguesPage(model: model)
            case .addons: AddonsPage(model: model)
            }
        }
        .id(model.place)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
    }
}
