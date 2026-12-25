import HarborKit
import SwiftUI

/// When Harbor counts as opened, and what is read then. What there is to it on the Mac too is `ComingBack`'s.
@MainActor
final class Returning {
    /// Away for less than this nobody was gone: a call's banner, a glance at another app.
    static let least = Duration.seconds(5)

    struct Deeds {
        /// Whether anything may be asked: not while a film plays, nor without a connection.
        let may: () -> Bool
        /// Harbor was opened, before anything is read.
        let opened: () -> Void
        let read: () async -> Void
        let turn: () async -> Void
    }

    private let rule: ComingBack, now: () -> ContinuousClock.Instant, deeds: Deeds
    private var front: Bool, left: ContinuousClock.Instant?
    /// Opened, and not everything has been read for it yet.
    private var owed = false
    private var shows = false
    private var coming: Task<Void, Never>?, turns: Task<Void, Never>?

    /// Made in the background it was never opened: what it read there may be hours old by then.
    init(front: Bool, rule: ComingBack = ComingBack(), now: @escaping () -> ContinuousClock.Instant = { .now }, _ deeds: Deeds) {
        self.front = front; self.rule = rule; self.now = now; self.deeds = deeds
        left = front ? nil : now()
    }

    convenience init(_ app: AppModel, front: Bool) {
        self.init(front: front, .of(app))
        app.whenOnline = { [weak self] in self?.online() }
    }

    func leaves() {
        guard front else { return }
        front = false
        left = now()
        coming?.cancel()
        look()
    }

    func opens() {
        guard !front else { return }
        front = true
        if let left, left.duration(to: now()) >= Self.least { owed = true; deeds.opened() }
        left = nil
        come(); look()
    }

    /// The connection is back.
    func online() { owed = true; come() }

    /// What kept it from being read is over.
    func resumes() { come() }

    func home(shows on: Bool) { shows = on; look() }

    private func come() {
        guard front, owed, deeds.may() else { return }
        coming?.cancel()
        coming = Task { [weak self, rule, deeds] in
            var read = false
            guard await rule.opened({ if deeds.may() { await deeds.read(); read = true } }), read else { return }
            // A film begun meanwhile kept some of it from being read.
            self?.owed = !deeds.may()
        }
    }

    private func look() {
        guard shows && front else { turns?.cancel(); turns = nil; return }
        guard turns == nil else { return }
        turns = Task { [rule, deeds] in await rule.whileHomeShows { await deeds.turn() } }
    }

    deinit { coming?.cancel(); turns?.cancel() }
}

extension Returning.Deeds {
    /// `limit`: a child's time is up, and the limit's page stands there in place of all others.
    @MainActor static func of(_ app: AppModel, limit: @escaping () -> Bool = { Running.shared.curfew?.count.over == true }) -> Self {
        Self(may: { [weak app] in app.map { $0.playback == nil && $0.watching.online } ?? false },
             // A child's way out is asked for once, not over itself, and not behind the limit's page.
             opened: { [weak app] in if let app, !app.center.asksParent, !limit() { app.askWhoAgain() } },
             read: { [weak app] in await app?.openedAgain() },
             turn: { [weak app] in await app?.homeTurn(beside: true) })
    }
}

/// Says when Home is what is seen, and when a film is over.
struct Returns: ViewModifier {
    let app: AppModel

    /// Sparing battery or data, Home waits for the next opening.
    static func homeShows(_ app: AppModel, _ way: Way = .shared, sparing: Bool) -> Bool {
        app.phase == .main && app.playback == nil && !sparing && way.tab == .home && way.steps[.home]?.isEmpty != false && way.settings == nil && way.editing == nil && !app.liesUnder
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: Self.homeShows(app, sparing: PhoneState.shared.saving || Reach.shared.sparing), initial: true) { _, on in Running.shared.returning?.home(shows: on) }
            .onChange(of: app.playback == nil) { _, over in if over { Running.shared.returning?.resumes(); app.settleHome() } }
            .onChange(of: TrailerStage.shared.spot != nil) { _, on in app.heroPlays = on }
            .onChange(of: app.watchedFilms) { _, all in app.browse?.watchedElsewhere(all) }
    }
}

extension AppModel {
    /// What was done on the TV or the Mac meanwhile: the account, its profiles, this one's settings, its library, its
    /// places and marks. The Mac spares the account when it was read minutes ago; a phone is opened to go on watching.
    func openedAgain() async {
        guard let p = active, phase == .main else { return }
        watching.send()
        // As they are kept here: what Settings last showed may be another profile's.
        await readConnections()
        let keys = center.keys, lists = connectedLists
        if harbor.signedIn { await refreshAccount() }
        func still() -> Bool { !Task.isCancelled && phase == .main && active?.syncId == p.syncId && playback == nil }
        guard still() else { return }
        await readSettingsAgain(p)
        guard still(), let now = active else { return }
        let key = await vault.stremioKey(holder(now))
        // Home may be on its way since the start: it read the library before all this.
        while homeFills, still() { try? await Task.sleep(for: .milliseconds(100)) }
        guard still() else { return }
        let loads = homeLoads
        if center.keys != keys { browseAgain(byItself: true) }
        else if key != activeKey || browse.map({ $0.profile != now }) ?? false || connectedLists != lists || home.isEmpty || home.rows.isEmpty && !now.kid {
            // Nothing to have rows from is what the page says already.
            loadsQuietly = home.rows.isEmpty && addons.isEmpty && browse?.hasKey == false
            refreshHome(byItself: true)
        } else {
            await readLibraryAgain(beside: true)
            // The Library page looks its titles up at leisure: the opening is through without that.
            if still(), let b = browse, b.libraryState == .ready { let read = activeKey == nil || libraryUnread ? nil : library, asOf = libraryAsOf; aside { await b.loadLibrary(read, asOf: asOf) } }
            // Whoever asked for less data has the rows when they pull for them, or start Harbor.
            if still(), !Reach.shared.sparing { rowsAgain() }
            return
        }
        // Read once Home has it.
        while homeLoads == loads || homeFills, still() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private var connectedLists: Set<Tracker> { Set(center.connections.filter(\.value.connected).keys) }

    /// What was changed here and is on its way stays as it is shown.
    private func readSettingsAgain(_ p: Profile) async {
        await settingsSaved()
        let read = Self.devSettings(await readSettings(p.syncId), environment)
        guard active?.syncId == p.syncId, let read, let shown = settings else { return }
        let changed = Set(read.keys).union(shown.keys).filter { read[$0] != shown[$0] }
        guard !changed.isEmpty else { return }
        settings = read
        noteWho()
        settingsChanged(changed, byItself: true)
    }
}
