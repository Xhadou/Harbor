import HarborKit
import SwiftUI

/// The services that keep what was watched, and whether each is connected.
struct TrackersPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                ForEach(SettingsCatalog.trackerTabs.filter { $0.shown(app) }) { t in
                    NavigationLink(value: Stop.page("trackers.\(t.id)")) { Standing(t.label, t.dot(app) ? tr("Connected") : nil) }
                }
            } footer: { Foot(tr("They keep what you watch, on every device and outside Loaf.")) }
        }
        .settingsList().navigationTitle(tr("Trackers"))
    }
}

/// The top of a tracker's page: whose sign-in, then who is signed in, or the way to connect.
struct TrackerTop: View {
    let tracker: Tracker
    @Environment(AppModel.self) private var app

    var body: some View {
        let state = app.center.connections[tracker] ?? Connection(own: true, connected: false, name: nil)
        Section {
            WhosePicker(own: state.own, title: tr("Account")) { own in Task { await app.useOwn(tracker.key, own) } }
            if state.connected {
                Line(state.name.map { "@" + $0 } ?? tr("Connected"), state.since.map { s in let a = trackerAge(s); return tr("Authorized {when}", ["when": tr(a.text, ["n": a.n])]) })
                if let page = state.name.flatMap(tracker.page(of:)) { WebRow(title: tr("Open profile"), page: page.absoluteString) }
                if app.active != nil, Tracker.pictured.contains(tracker) || tracker == .mal { Toggle(tracker.wearing, isOn: Binding { app.flag(tracker.wears) } set: { wear($0) }) }
                if state.own { Button(action: leave) { Line(tr("Disconnect"), danger: true) } }
            } else {
                if state.own { Button { SettingsWay.shared.connects = tracker } label: { Line(tr("Connect {service}", ["service": tracker.label])) } } else { Text(tr("Not connected")).foregroundStyle(Theme.inkMuted) }
                WebRow(title: tr("About {service}", ["service": tracker.label]), page: tracker.home)
            }
        } footer: { Foot(tr(state.connected ? tracker.works : tracker.about)) }
            .animation(Motion.quick, value: state)
    }

    private func wear(_ on: Bool) {
        guard let p = app.active, on != app.flag(tracker.wears) else { return }
        Task { await app.wear(tracker, on, p) }
    }

    private func leave() {
        let app = app, t = tracker
        app.center.confirm(tr("Disconnect"), tr(t.leaving), tr("Disconnect")) {
            if app.flag(t.wears), let p = app.active { app.wear(nil, p) }
            await app.disconnect(t)
        }
    }
}

private extension Tracker {
    @MainActor var wearing: String {
        switch self {
        case .trakt: tr("Use my Trakt avatar as my Loaf avatar")
        case .simkl: tr("Use my Simkl avatar as my Loaf avatar")
        case .mal: tr("Use MyAnimeList avatar")
        case .aniList: tr("Use my AniList avatar as my Loaf avatar")
        }
    }
}

// MARK: Connecting

/// What a sheet that connects something has around it.
private struct ConnectSheet<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PadPage { VStack(spacing: 26) { content } }
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
    }
}

private struct Waiting: View {
    let text: String
    var body: some View { HStack(spacing: 10) { ProgressView(); Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted) }.frame(minHeight: 44) }
}

/// The way each of them is signed in to.
struct ConnectTracker: View {
    let tracker: Tracker
    var body: some View {
        switch tracker { case .trakt, .simkl: CodeSheet(tracker: tracker); case .mal: MalSheet(); case .aniList: AniListSheet() }
    }
}

/// Trakt and Simkl: their page is opened, the code typed there, and it is connected.
struct CodeSheet: View {
    enum Step: Equatable { case asking, waiting(DeviceCode), connected(String), stopped(String, String) }

    let tracker: Tracker
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.asking
    @State private var turn = 0
    @State private var door = SignInDoor()
    private var trakt: Bool { tracker == .trakt }

    var body: some View {
        ConnectSheet(title: tr("Connect {service}", ["service": tracker.label])) {
            switch step {
            case .asking: Waiting(text: trakt ? tr("Requesting code from Trakt…") : tr("Requesting code from Simkl…")).transition(.opacity)
            case .waiting(let c):
                VStack(spacing: 26) {
                    GateHead(symbol: "iphone", title: trakt ? tr("Authorize Loaf on Trakt") : tr("Authorize Loaf on Simkl"), text: tr("Open {site} and enter this code there.", ["site": c.url]))
                    VStack(spacing: 8) { GateCodeBox(code: c.userCode); CopyButton(text: c.userCode).buttonStyle(QuietWords()) }
                    MainButton(tr("Open {site}", ["site": trakt ? "trakt.tv" : "simkl.com"]), busy: door.busy) { System.copy(c.userCode); Task { await door.open(URL(string: "https://" + c.url)) } }
                    if door.failed { GateWhy(door.why) }
                    Waiting(text: trakt ? tr("Waiting for you to authorize on trakt.tv…") : tr("Waiting for you to authorize on simkl.com…"))
                }
                .transition(.opacity)
            case .connected(let text): GateHead(symbol: "checkmark", title: tr("Connected"), text: text).transition(.opacity)
            case .stopped(let name, let why):
                VStack(spacing: 26) { GateHead(symbol: "exclamationmark.triangle", title: name, text: why); MainButton(tr("Try again")) { turn += 1 } }.transition(.opacity)
            }
        }
        .shows(page: $door.page)
        .task(id: turn) { await connect() }
    }

    private func go(_ next: Step) { withAnimation(Motion.quick) { step = next } }

    private func connect() async {
        guard let p = app.active else { return }
        let lost = trakt ? tr("Couldn't reach Trakt") : tr("Couldn't reach Simkl")
        go(.asking)
        do {
            let c = try await app.trackers.deviceCode(tracker)
            go(.waiting(c))
            let why = await app.trackers.await(p.syncId, c)
            guard !Task.isCancelled else { return }
            door.page = nil
            switch why {
            case nil:
                await app.readConnections()
                let name = app.center.connections[tracker]?.name
                go(.connected(name.map { tr(trakt ? "Connected as @{username}" : "Connected as {username}", ["username": $0]) } ?? (trakt ? tr("Connected to Trakt") : tr("Connected to Simkl"))))
                System.announce(tr("Connected"))
                app.browseAgain()
                try? await Task.sleep(for: .seconds(1.6))
                if !Task.isCancelled { dismiss() }
            case Trackers.ranOut?: go(.stopped(tr("Code expired"), tr("The authorization code timed out before you finished. Try again.")))
            case Trackers.toldNo?: go(.stopped(tr("Access denied"), tr("Authorization was denied. Try again if this was unintentional.")))
            case let why?: go(.stopped(lost, tr(why)))
            }
        } catch is CancellationError {} catch let e as TrackerRefused { go(.stopped(lost, tr(e.message))) } catch { if !Task.isCancelled { go(.stopped(lost, tr("Something went wrong. Try again."))) } }
    }
}

/// MyAnimeList: its page hands the code back by itself, or it is pasted here.
struct MalSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var attempt = BrowserSignIn.Mal()
    @State private var draft = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ConnectSheet(title: tr("Connect MyAnimeList")) {
            GateHead(symbol: "person.badge.key", title: tr("Authorize Loaf on MyAnimeList"), text: tr("Approve Loaf on its page. If it doesn't come back by itself, paste the code it shows below."))
            MainButton(tr("Open {site}", ["site": "myanimelist.net"]), go: open)
            GateBox { TextField(tr("Paste the code or page URL"), text: $draft).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit { check(malCode(draft)) } }
            if let error { GateWhy(error) }
            MainButton(tr("Connect"), busy: busy) { check(malCode(draft)) }.opacity(malCode(draft).isEmpty ? 0.45 : 1).disabled(malCode(draft).isEmpty)
        }
        .onDisappear { BrowserSignIn.putAway() }
    }

    private func open() {
        BrowserSignIn.putAway()
        attempt = BrowserSignIn.Mal()
        let mine = attempt
        Task { if let code = await mine.ask() { check(code) } }
    }

    private func check(_ code: String) {
        guard !busy, !code.isEmpty, let p = app.active else { return }
        BrowserSignIn.putAway()
        busy = true
        Task {
            defer { busy = false }
            do {
                let answer = try await attempt.tokens(code, app.outside)
                if let why = await app.trackers.signedIn(p.syncId, .mal, answer: answer) { return withAnimation(Motion.quick) { error = tr(why) } }
                await app.readConnections()
                app.browseAgain()
                dismiss()
            } catch { withAnimation(Motion.quick) { self.error = tr("Something went wrong. Try again.") } }
        }
    }
}

/// AniList shows its token on a page, which is pasted here.
struct AniListSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var busy = false
    @State private var error: String?
    @State private var door = SignInDoor()

    var body: some View {
        ConnectSheet(title: tr("Connect {service}", ["service": "AniList"])) {
            GateHead(symbol: "person.badge.key", title: tr("Authorize Loaf on AniList"), text: tr("Approve Loaf on AniList's page, copy the token it shows, or the page's address, and paste it below."))
            MainButton(tr("Open {site}", ["site": "anilist.co"]), busy: door.busy) { Task { await door.open(BrowserSignIn.aniListPage) } }
            if door.failed { GateWhy(door.why) }
            GateBox { SecureField(tr("Paste the address or token from AniList"), text: $draft).submitLabel(.go).onSubmit(send) }
            if let error { GateWhy(error) }
            MainButton(tr("Connect"), busy: busy, go: send).opacity(draft.isEmpty ? 0.45 : 1).disabled(draft.isEmpty)
        }
        .shows(page: $door.page)
    }

    private func send() {
        guard !busy, !draft.isEmpty, let p = app.active else { return }
        busy = true
        withAnimation(Motion.quick) { error = nil }
        Task {
            let why = await app.trackers.signedIn(p.syncId, .aniList, answer: BrowserSignIn.aniListToken(draft))
            await app.readConnections()
            busy = false
            if let why { withAnimation(Motion.quick) { error = tr(why) } } else { app.browseAgain(); dismiss() }
        }
    }
}

// MARK: The watchlist, there and back

struct MoverRows: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let mover = app.browse?.mover {
            Section {
                Button { mover.export(app.center, asks: stays) } label: { HStack { Line(tr("Export to Trakt")); if mover.now == .reading(.out) { ProgressView() } } }.disabled(mover.busy).lights("trakt#export")
                Button { mover.bring(app.center, asks: stays) } label: { HStack { Line(tr("Import from Trakt")); if mover.now == .reading(.back) { ProgressView() } } }.disabled(mover.busy).lights("trakt#import")
                switch mover.now {
                case .idle, .reading: EmptyView()
                case .moving(let text): HStack(spacing: 12) { ProgressView(); Text(text).foregroundStyle(Theme.inkMuted).monospacedDigit() }
                case .done(let text, _): Text(text).foregroundStyle(Theme.inkMuted)
                }
            } header: { Text(tr("Move your watchlist")) } footer: { Foot(tr("Copy your Loaf watchlist over to Trakt, or pull your Trakt watchlist into Loaf.")) }
                .onDisappear { if !mover.busy { mover.dismiss() } }
        }
    }

    /// Settings may be closed and another profile opened while the list is read: that one isn't asked.
    private var stays: () -> Bool { { [app, id = app.active?.syncId] in app.center.isOpen && app.active?.syncId == id } }
}

// MARK: Letterboxd

/// An address from stremboxd.com, installed as the addon it is.
struct LetterboxdRows: View {
    @Environment(AppModel.self) private var app
    @State private var address = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var looked = false

    var body: some View {
        let desk = app.extras.sites, addon = desk.stremboxd
        Group {
            if let addon { connected(addon) } else if app.center.shelf == nil { Section { ProgressView().frame(maxWidth: .infinity).task(look) } }
            else if let refused = app.addonsRefused { Restricted(text: refused) } else { paste(desk) }
        }
        .animation(Motion.quick, value: addon).animation(Motion.quick, value: problem)
    }

    private var site: some View { WebRow(title: tr("Open stremboxd.com"), page: SiteDesk.site.absoluteString).lights("letterboxd#site").task(look) }

    /// Once: each look reads the addons' manifests.
    private func look() async {
        guard !looked else { return }
        looked = true
        await app.readShelf()
    }

    @ViewBuilder private func paste(_ desk: SiteDesk) -> some View {
        Section { site } footer: {
            Foot(desk.setUpAgain ? tr("Letterboxd has to be set up again, with an address from stremboxd.com.") : tr("Letterboxd comes through Stremboxd. Get an address at stremboxd.com and paste it here."))
        }
        Section {
            TextField("https://…/manifest.json", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit(install)
                .environment(\.layoutDirection, .leftToRight).accessibilityLabel(tr("Your stremboxd.com address")).disabled(busy).lights("letterboxd#address")
            PasteButton(payloadType: String.self) { s in Task { @MainActor in if let s = s.first { address = s } } }.buttonBorderShape(.capsule).tint(Theme.elevated).disabled(busy)
            Button(action: install) { HStack { Line(tr("Install")); if busy { Spacer(); ProgressView() } } }.disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: { Text(tr("Your stremboxd.com address")) } footer: { if let problem { Text(problem).foregroundStyle(Theme.danger) } }
            .onChange(of: address) { problem = nil }
    }

    @ViewBuilder private func connected(_ a: JSON.Object) -> some View {
        Section { Text(tr("Connected")); site } footer: { Foot(tr("What it shows is chosen at stremboxd.com.")) }
        if app.addonsRefused == nil {
            Section { Button { app.askToRemove(a) { [app] in app.extras.sites.remove($0) } } label: { Line(tr("Remove {name}", ["name": AddonManager.nameOf(a)]), danger: true) }.disabled(app.extras.addons.busy.contains(AddonManager.urlOf(a) ?? "")) }
        }
    }

    private func install() {
        guard !busy, !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        Task {
            problem = await app.extras.sites.install(address)
            if problem == nil { address = "" }
            busy = false
        }
    }
}

// MARK: PublicMetaDB

struct PublicMetaRows: View {
    @Environment(AppModel.self) private var app
    @State private var ask: Ask?

    var body: some View {
        let state = app.extras.sites.publicMetaState
        Section {
            WhosePicker(own: state.own, title: tr("Account")) { own in Task { await app.useOwn(PublicMetaDb.key, own) } }
            if state.connected {
                Line(tr("Connected"), state.name)
                WorkRow(title: tr("Verify connection")) {
                    guard let p = app.active else { return }
                    let good = await app.extras.sites.publicMeta.verify(p.syncId)
                    app.center.say(good ? tr("Connection verified") : tr("Connection failed"), bad: !good)
                }
                if state.own { Button(action: leave) { Line(tr("Disconnect"), danger: true) } }
            } else if state.own {
                Button(action: connect) { Line(tr("Connect {service}", ["service": "PublicMetaDB"])) }.asks(for: $ask)
                WebRow(title: tr("Get an API key"), page: PublicMetaDb.site)
            } else { Text(tr("Not connected")).foregroundStyle(Theme.inkMuted) }
        } footer: { Foot(state.connected ? tr("Loaf will scrobble your playback progress and sync watch history with PublicMetaDB.") : tr("Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.")) }
            .animation(Motion.quick, value: state)
    }

    private func connect() {
        let app = app
        ask = Ask(title: tr("Connect {service}", ["service": "PublicMetaDB"]), hint: tr("API Key"), secure: true, action: tr("Connect")) { typed in
            guard let p = app.active else { return nil }
            guard await app.extras.sites.publicMeta.connect(p.syncId, key: typed, username: "") else { return tr("Invalid API key or unable to reach PublicMetaDB") }
            await app.readConnections()
            return nil
        }
    }

    private func leave() {
        let app = app
        app.center.confirm(tr("Disconnect PublicMetaDB?"), tr("Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile."), tr("Disconnect")) {
            guard let p = app.active else { return }
            await app.extras.sites.publicMeta.disconnect(p.syncId)
            await app.readConnections()
        }
    }
}
