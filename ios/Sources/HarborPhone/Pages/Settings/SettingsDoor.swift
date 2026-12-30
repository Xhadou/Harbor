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

    /// Once the sheet is gone: whoever opens Settings next, maybe in another profile, begins with nothing of this.
    func forget(_ app: AppModel) {
        guard Self.front(app) == nil else { return }
        startOver()
        app.extras.addons.sheet = nil
    }

    func startOver() { path = []; found = nil; connects = nil; wanted = nil }
}

/// Settings over the tabs, or the PIN that guards it, in one sheet: the one fades into the other.
struct SettingsLayer: ViewModifier {
    let app: AppModel
    @State private var way = Way.shared
    @State private var door = SettingsWay.shared

    func body(content: Content) -> some View {
        let front = SettingsWay.front(app)
        content
            .sheet(isPresented: Binding { front != nil } set: { if !$0 { door.asked(nil, app, way) } }, onDismiss: { door.forget(app) }) { SettingsSheet().modifier(ShowsRecoveryKey(app: app)).modifier(TvLayer(app: app, when: front != nil)).environment(app).says(app) }
            .onChange(of: way.settings, initial: true) { _, now in if now != nil || SettingsWay.front(app) == .settings { door.asked(now, app, way) } }
            .onChange(of: front) { _, now in door.turned(now, app, way) }
    }
}

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    /// What was last shown, so that the sheet isn't empty while it goes down.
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
