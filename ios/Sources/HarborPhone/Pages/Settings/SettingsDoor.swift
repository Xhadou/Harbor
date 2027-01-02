import HarborKit
import SwiftUI

/// The way into Settings. The shared model holds whether it is open, or waits for a PIN first; `Way.settings`
/// is what the phone's pages ask for. Here the two meet, and the page asked for outlives the PIN.
@MainActor
@Observable
final class SettingsWay {
    static let shared = SettingsWay()
    enum Front { case settings, pin, parent }

    var path: [Stop] = []
    /// The row a search led to, lit for a moment.
    var found: String?
    /// The tracker that is being connected. Here and not in its row: a sheet on a section belongs to each of its rows, and the row goes once it is connected.
    var connects: Tracker?
    /// The first page is being searched. Here, because the swipe from the edge ends that before it ends Settings.
    var searching = false
    @ObservationIgnored private var wanted: String?

    static func front(_ app: AppModel) -> Front? { app.center.asksParent ? .parent : app.center.asksPin ? .pin : app.center.isOpen ? .settings : nil }

    func asked(_ o: Way.SettingsOpening?, _ app: AppModel, _ way: Way) {
        guard let o else {
            wanted = nil
            if app.center.asksPin || app.center.asksParent { app.cancelSettingsPin() }
            return app.closeSettings()
        }
        switch Self.front(app) {
        case .settings: if let p = o.page { path = SettingsCatalog.way(to: p) }
        case .pin, .parent: wanted = o.page ?? wanted
        case nil:
            wanted = o.page
            app.openSettings()
            if Self.front(app) == nil { wanted = nil; way.settings = nil }
        }
    }

    func turned(_ front: Front?, _ app: AppModel, _ way: Way) {
        switch front {
        case .settings:
            path = SettingsCatalog.way(to: wanted ?? app.center.page)
            wanted = nil
            if way.settings == nil { way.settings = .init() }
        case .pin, .parent: break
        case nil:
            way.settings = nil
            connects = nil
            app.center.show(page: "root")
        }
    }

    /// Once the page is gone: whoever opens Settings next, maybe in another profile, begins with nothing of this.
    func forget(_ app: AppModel) {
        guard Self.front(app) == nil else { return }
        startOver()
        app.extras.addons.sheet = nil
    }

    func startOver() { path = []; found = nil; connects = nil; wanted = nil; searching = false }

    /// True where the swipe was used up on a search.
    func swipeEndsSearch() -> Bool {
        guard searching else { return false }
        searching = false
        return true
    }
}

/// Settings over the tabs, or the PIN that guards it, on one page from the side: the one fades into the other.
struct SettingsLayer: ViewModifier {
    let app: AppModel
    @State private var way = Way.shared
    @State private var door = SettingsWay.shared
    /// How far a finger has drawn the page aside.
    @State private var drawn: CGFloat = 0
    /// A finger is on the edge. It falls back on its own when the system takes the touch away, which ends no gesture.
    @GestureState private var held = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        let front = SettingsWay.front(app)
        content
            .accessibilityHidden(front != nil)
            .overlay {
                GeometryReader { place in
                    ZStack {
                        if front != nil { page(place.size.width).transition(reduce ? .opacity : .move(edge: .trailing)) }
                    }
                    .animation(Motion.pick(front != nil ? Motion.open : Motion.close, reduce: reduce), value: front != nil)
                }
                // The page reaches under the clock and the home bar; what stands on it doesn't.
                .ignoresSafeArea(.container, edges: .horizontal)
            }
            .onChange(of: way.settings, initial: true) { _, now in if now != nil || SettingsWay.front(app) == .settings { door.asked(now, app, way) } }
            .onChange(of: front) { old, now in
                // Else the keyboard of the page underneath stays up, over the PIN pad.
                if old == nil { System.endTyping() }
                door.turned(now, app, way)
            }
            // Opened again before it had gone: it stands where it belongs.
            .onChange(of: front != nil) { _, open in if open { drawn = 0 } }
    }

    private func page(_ width: CGFloat) -> some View {
        SettingsSheet().modifier(ShowsRecoveryKey(app: app)).modifier(TvLayer(app: app, when: SettingsWay.front(app) != nil)).environment(app).says(app)
            .background(Theme.canvas.ignoresSafeArea())
            // Further in, the system's own swipe goes back a page.
            .overlay(alignment: .leading) { if SettingsWay.front(app) == .pin || door.path.isEmpty { edge(width) } }
            .offset(x: direction == .rightToLeft ? -drawn : drawn)
            .accessibilityAddTraits(.isModal).accessibilityAction(.escape) { if !door.swipeEndsSearch() { close() } }
            .onDisappear { drawn = 0; door.forget(app) }
    }

    /// The strip along the leading edge that the page is drawn away by.
    private func edge(_ width: CGFloat) -> some View {
        Color.clear.frame(width: 18).contentShape(.rect).ignoresSafeArea()
            .gesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .updating($held) { _, state, _ in state = true }
                .onChanged { if !door.searching { drawn = max(0, along($0.translation.width)) } }
                .onEnded {
                    if along($0.translation.width) > width / 3 || along($0.predictedEndTranslation.width) > width * 0.6, !door.swipeEndsSearch() { close() }
                })
            // Let go short of the way out, or taken away: back into place.
            .onChange(of: held) { _, now in if !now, SettingsWay.front(app) != nil { withAnimation(Motion.close) { drawn = 0 } } }
    }

    private func along(_ x: CGFloat) -> CGFloat { direction == .rightToLeft ? -x : x }
    private func close() { door.asked(nil, app, way) }
}

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    /// What was last shown, so that the page isn't empty while it goes.
    @State private var last = SettingsWay.Front.settings

    var body: some View {
        let now = SettingsWay.front(app) ?? last
        ZStack {
            switch now {
            case .settings: SettingsPages().transition(.opacity)
            case .pin: if let p = app.active {
                PinPad(profile: p, title: tr("Enter your PIN"), text: tr("Parental controls are on. Enter your PIN to access settings."), cancel: app.cancelSettingsPin) { _ in withAnimation(Motion.open) { app.settingsPinProved() } }.transition(.opacity)
            }
            case .parent: if let p = app.active {
                PinPad(profile: p, title: tr("Grown-ups only"), text: tr("Ask a grown-up to enter the parent PIN."), cancel: app.cancelSettingsPin) { _ in app.leaveProfile(for: app.center.leavingFor) }.transition(.opacity)
            }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: now, initial: true) { last = $1 }
    }
}
