import AppKit
import HarborKit
import Observation

/// The Dock icon's menu, while Harbor runs and for when it is quit (native-dock-state.ts), and what
/// is done with a choice from either.
@MainActor
public final class DockDesk: NSObject {
    private unowned let app: AppModel
    private var pending: DockChoice?
    private var kept: QuitMenu?
    private var keeping: Task<Void, Never>?

    init(app: AppModel) { self.app = app }

    /// Takes up what was chosen while Harbor was quit, then keeps the saved menu in step.
    func start() {
        if app.phase == .who, let choice = DockChoice.take(in: AppPaths.support) {
            let plan = choice.plan(profiles: app.profiles) { app.hasPin($0) }
            if plan.acts { pending = choice }
            if let p = plan.profile, !app.asksParent(before: p) { app.enter(p) }
        }
        look()
    }

    private func look() {
        withObservationTracking { keep(); carryOut() } onChange: { [weak self] in
            Task { @MainActor in self?.look() }
        }
    }

    // MARK: While Harbor is quit

    private func keep() {
        guard let menu = quitMenu, menu != kept else { return }
        keeping?.cancel()
        // Titles that have to go, go at once; the rest waits until nothing is moving.
        if menu.recent.isEmpty { return write(menu) }
        keeping = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.write(menu) }
        }
    }

    /// Before the app quits.
    func finish() {
        keeping?.cancel()
        if let menu = quitMenu, menu != kept { write(menu) }
    }

    private func write(_ menu: QuitMenu) {
        kept = menu
        do { try menu.save(in: AppPaths.support) } catch { log.error("Dock menu not saved: \(error.localizedDescription, privacy: .public)") }
    }

    /// Nil while there is nothing to say: at the picker of a new launch the last profile's stays.
    private var quitMenu: QuitMenu? {
        _ = (app.center.pinsChanged, app.language)
        let words = (tr("Continue Watching"), tr("Search"), tr("Settings"))
        guard let p = app.active else {
            guard app.phase == .signIn else { return nil }
            return QuitMenu(profileId: "", hasPin: false, kid: false, recent: [], recentTitle: words.0, search: words.1, settings: words.2)
        }
        let menu = QuitMenu(profileId: p.syncId, hasPin: app.hasPin(p), kid: p.kid, recent: recent, recentTitle: words.0, search: words.1, settings: words.2)
        // Empty until Home has loaded; another profile's titles still go at once.
        if menu.recent.isEmpty, app.homeLoading || app.settingUp, kept?.profileId == p.syncId || kept == nil, !p.kid, !app.hasPin(p) { return nil }
        return menu
    }

    private var recent: [DockTitle] {
        app.home.continueWatching.prefix(QuitMenu.limit).map { c in
            let place = c.season.flatMap { s in c.episode.map { "S\(s) E\($0)" } }
            return DockTitle(id: c.id, title: c.title.name, subtitle: c.title.isMovie ? nil : place)
        }
    }

    // MARK: While it runs

    /// Nothing while a film covers the window: going elsewhere under it would change where it returns to.
    public func menu() -> NSMenu? {
        guard !app.covered else { return nil }
        let inside = app.phase == .main, kid = app.active?.kid == true
        guard inside ? !kid : app.phase == .who else { return nil }
        let menu = NSMenu()
        let titles = inside ? recent : []
        if !titles.isEmpty {
            let heading = NSMenuItem(title: tr("Continue Watching"), action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for t in titles { menu.addItem(item(t.label, DockChoice(.resume, id: t.id, profileId: app.active?.syncId))) }
            menu.addItem(.separator())
        }
        menu.addItem(item(tr("Search"), DockChoice(.search)))
        menu.addItem(item(tr("Settings"), DockChoice(.settings)))
        return menu
    }

    private func item(_ title: String, _ choice: DockChoice) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = choice
        return item
    }

    @objc func choose(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? DockChoice else { return }
        app.showWindow()
        pending = choice
        // The window may only just be opening.
        app.nextFrame { self.carryOut() }
    }

    /// At the picker a choice waits for whoever goes in.
    private func carryOut() {
        guard app.phase == .main, !app.settingUp, let choice = pending else { return }
        pending = nil
        guard !app.covered, app.active?.kid == false else { return }
        Task {
            switch choice.action {
            case .settings: app.openSettings()
            case .search:
                if app.center.isOpen { app.closeSettings(); try? await Task.sleep(for: .milliseconds(20)) }
                if await comes({ self.app.browse != nil }) { app.openSearch() }
            case .resume:
                // A cold start still has the list and the addons to read.
                guard app.active?.syncId == choice.profileId, await comes({ !self.app.homeLoading && !self.app.addons.isEmpty }),
                      let c = app.home.continueWatching.first(where: { $0.id == choice.id }), !app.covered else { return }
                if app.center.isOpen { app.closeSettings(); try? await Task.sleep(for: .milliseconds(20)) }
                app.searching = false
                app.resume(c)
            }
        }
    }

    private func comes(_ ready: () -> Bool) async -> Bool {
        let who = app.active?.syncId
        for _ in 0..<200 where !ready() { try? await Task.sleep(for: .milliseconds(100)) }
        return ready() && app.active?.syncId == who && app.phase == .main
    }
}
