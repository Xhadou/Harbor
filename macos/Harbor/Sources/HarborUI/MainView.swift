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
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// This view offers a sidebar. Tiles that fill the window have none, and neither has the picking of a source.
    private var offers: Bool { model.center.isOpen || (model.pages.last.map { !$0.isSources } ?? !model.wide) }
    /// As the person keeps it, except that Settings has its pages in it.
    private var shows: Bool { offers && (model.center.isOpen || Chrome.shared.open) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            stack
                // What asks over the page has the keys to itself.
                .disabled(model.desk.dialog != nil)
                .accessibilityHidden(model.desk.dialog != nil || model.center.isOpen)
            SettingsLayer(model: model).id(model.language)
            SidebarPane(model: model)
            HStack(spacing: 0) {
                ChromeButtons(model: model, offers: offers)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    SleepCorner(model: model)
                    DownloadsCorner(model: model)
                    PartyCorner(model: model)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { Chrome.shared.corner = $0 }
            }
            .disabled(model.desk.dialog != nil || model.center.dialog != nil)
            .accessibilityHidden(model.covered || model.desk.dialog != nil)
        }
        .ignoresSafeArea()
        .overlay { PartyPointers(model: model) }
        .modifier(SearchFollows(model: model))
        .modifier(CollectionSheets(model: model)).modifier(AddonSheets(model: model)).modifier(ShowsRecoveryKey(model: model))
        .onChange(of: windowWidth < 840, initial: true) { _, narrow in Chrome.shared.narrow = narrow }
        .onChange(of: model.place) { Chrome.shared.peeks = false }
        .onChange(of: Reach(shows: shows, width: windowWidth < 1000 ? 208 : 240), initial: true) { old, now in
            Chrome.shared.show(now.shows, width: now.width, moving: old != now && old.width == now.width && !reduceMotion && (model.playback == nil || model.playingAside))
        }
        .overlay { SettingsPinGate(model: model) }
        .overlay { VoyageLaunchLayer(desk: model.extras.voyage) }
        .overlay { DeskLayer(desk: model.desk, saying: model.saying).id(model.language) }
        .environment(\.localArt, model.browse?.localArt)
        .modifier(CardsInEffect(model: model))
    }

    /// The pages the place is out of sight behind. The search lets it show.
    private var covering: Int { model.pages.count { $0.page != .search } }

    private struct Reach: Equatable { var shows: Bool; var width: CGFloat }

    /// The place and the pages laid over it, each as large as the window: artwork runs on beneath the
    /// sidebar, and everything else keeps clear of it.
    private var stack: some View {
        // A reader, so nothing on a page can push the window about: pages are given its size and never ask for one.
        GeometryReader { geo in
            let container = geo.frame(in: .pages)
            ZStack(alignment: .topLeading) {
                PlaceView(model: model)
                    .besideSidebar()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(model.pages.isEmpty && !model.center.isOpen)
                    .accessibilityHidden(!model.pages.isEmpty)
                    .environment(\.artLive, covering < 2)
                    // A page's last row of pixels lets the one below through; cover it.
                    .overlay(alignment: .bottom) {
                        Theme.canvas.frame(height: 3).opacity(covering == 0 ? 0 : 1).allowsHitTesting(false)
                    }
                ForEach(Array(model.pages.enumerated()), id: \.element.id) { i, entry in
                    ZStack { page(entry, top: i == model.pages.count - 1).id(entry.turn).transition(.opacity) }
                        .besideSidebar()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .background(entry.page == .search ? Color.clear : Theme.canvas)
                        .zIndex(Double(i + 1))
                        .transition(transition(entry, container: container))
                        .allowsHitTesting(i == model.pages.count - 1)
                        .accessibilityHidden(i != model.pages.count - 1)
                        // The one under the top keeps its pictures for the way back; those further
                        // down get theirs again when they are next.
                        .environment(\.artLive, model.pages[min(i + 1, model.pages.count)...].count { $0.page != .search } < 2)
                }
            }
            .id(model.language)
            .onChange(of: geo.size.width - Chrome.shared.inset, initial: true) { _, w in PageFit.shared.set(width: w) }
        }
        .background(Theme.canvas)
        .clipped()
        .contentShape(Rectangle())
        .panelMenu { PageMenu(model: model) }
        .overlay(alignment: .bottomTrailing) { if model.active?.kid != true { RecordingPill(recorder: model.extras.liveDesk.recorder) } }
        .overlay(alignment: .bottomTrailing) {
            QueuePill(model: model).padding(.trailing, 24).padding(.bottom, model.extras.liveDesk.recorder.all.isEmpty ? 24 : 72)
        }
        .overlay(alignment: .bottom) { if let s = model.saying, model.desk.dialog == nil { SayingView(saying: s).id(s.id).padding(.leading, Chrome.shared.inset) } }
    }

    @ViewBuilder private func page(_ entry: PageEntry, top: Bool) -> some View {
        switch entry.page {
        case .title(let ref): TitleView(model: model, ref: ref, active: top && !model.center.isOpen)
        case .sources(let request) where !request.season.isEmpty: SeasonDownloadView(model: model, request: request, active: top && !model.center.isOpen)
        case .sources(let request): PickerPage(model: model, request: request, active: top && !model.center.isOpen)
        default: if let b = model.browse { BrowsePageView(model: model, session: b, page: entry.page, active: top && !model.center.isOpen) }
        }
    }

    private func transition(_ entry: PageEntry, container: CGRect) -> AnyTransition {
        if reduceMotion { return .opacity }
        switch entry.page {
        case .search: return .searchPanel
        case .title, .list, .person, .people, .saga, .collection, .editCollection, .addonCollection, .queue, .facts, .curated, .award, .brands, .service, .stats, .addon, .addonOrder, .sports, .group, .groupList, .folder, .folderList, .episode, .profile, .editProfile:
            guard let origin = entry.origin, container.width > 0 else {
                return .opacity.combined(with: .scale(scale: 0.97))
            }
            return .modifier(
                active: ZoomFromCard(progress: 0, origin: origin, container: container),
                identity: ZoomFromCard(progress: 1, origin: origin, container: container))
        case .sources:
            return .opacity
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
                    CardPicture(origin.art, width: start.width, height: start.height, anchor: origin.round ? .face : .center, atOnce: true)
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
        let playing = taken
        content
            .focusable(active)
            .focusEffectDisabled()
            .focused(focused)
            .task(id: active && !playing) {
                guard active && !playing else { return }
                // Asked anew each time: a page on its way out runs on, and would take the player's keys.
                await claimKeys(focused, unless: { taken })
            }
    }

    private var taken: Bool {
        (!over && (model.playerCovers || model.peerQuestion != nil)) || model.desk.dialog != nil || model.adding != nil || model.picturing != nil || model.viewing != nil || PanelKeys.shared.taken
    }
}

/// Asks for the keyboard now and on the next turns: a view on its way out keeps it until it has gone.
@MainActor func claimKeys(_ focused: FocusState<Bool>.Binding, unless busy: () -> Bool = { false }) async {
    for wait in [0, 60, 300, 700] {
        guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
        if !focused.wrappedValue, !busy() { focused.wrappedValue = true }
    }
}

// MARK: Places

struct PlaceView: View {
    let model: AppModel
    private struct Shown: Hashable { var place: Place; var turn: Int }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch model.place {
            case .home: HomeView(model: model)
            case .discover, .movies, .shows, .anime, .kids: FeedPage(model: model, place: model.place)
            case .vod: if let l = model.extras.live { PlaylistFilmsPage(model: model, live: l, shelf: l.films).id(l.profile.syncId) }
            case .live: if let l = model.extras.live { LivePage(model: model, live: l, browse: l.page).id(l.profile.syncId) }
            case .sports: if let m = model.extras.sports.model { SportsPage(model: model, desk: model.extras.sports).id(m.profile.syncId) }
            case .library: if let b = model.browse { LibraryPage(model: model, session: b) }
            case .collections: if let b = model.browse { CollectionsPage(model: model, session: b) }
            case .downloads: DownloadsView(model: model, center: model.extras.downloads)
            case .calendar: if let b = model.browse { CalendarPage(model: model, session: b) }
            case .catalogs: CataloguesPage(model: model)
            case .addons: AddonsPage(model: model)
            }
        }
        .environment(\.placeTop, model.placeTurn)
        .id(Shown(place: model.place, turn: model.placeBuilt))
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
    }
}
