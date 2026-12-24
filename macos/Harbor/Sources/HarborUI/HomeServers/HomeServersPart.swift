import AppKit
import HarborKit
import SwiftUI

/// Settings › Sources › Home servers (home-servers-tab.tsx): the profile's Plex, Jellyfin and Emby.
struct HomeServersPart: View {
    let model: AppModel
    private var servers: HomeServers { model.servers }

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            ForEach(servers.connections) { c in ServerLines(model: model, server: c).transition(.opacity) }
            SettingLines {
                SettingLine(id: "homeServers.add", title: servers.connections.isEmpty ? tr("No home servers connected") : tr("Add another home server"),
                            desc: tr("Add as many Jellyfin, Emby, or Plex servers as you use."), press: connect) {
                    Button(tr("Connect server"), action: connect).buttonStyle(.settingMain)
                }
            }
        }
        .animation(Motion.quick, value: servers.connections)
        .task { await servers.watchHealth() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await servers.probeAll() } }
    }

    private func connect() { model.connectServer() }
}

extension AppModel {
    /// Also from the library, where there is no server yet.
    func connectServer(_ existing: ServerConnection? = nil) {
        guard let p = active, !p.kid else { return }
        center.ask { close in ServerEditor(model: self, profile: p.syncId, existing: existing, close: close) }
    }
}

private struct ServerLines: View {
    let model: AppModel
    let server: ServerConnection
    @State private var more = MenuOpener()
    @State private var libraries = MenuOpener()
    @State private var quality = MenuOpener()
    @State private var refresh = MenuOpener()
    @State private var unit = MenuOpener()

    private var servers: HomeServers { model.servers }

    var body: some View {
        let id = "server.\(server.id)"
        SettingLines {
            SettingLine(id: id, title: server.name, desc: about, press: { more.open(actions) }) {
                ServerMark(provider: server.provider)
            } control: {
                HStack(spacing: 12) {
                    status
                    Button(step == nil ? tr("Sync now") : tr("Syncing…"), action: sync).buttonStyle(.setting).disabled(step != nil || !server.enabled)
                    RowMenu(items: actions, opener: more)
                }
            }
            if let known = servers.libraries[server.id], known.count > 1 {
                let items = choices(known)
                SettingLine(id: "\(id).libraries", title: tr("Libraries"), desc: tr("Which of the libraries on {name} Harbor shows.", ["name": server.name]), press: { libraries.open(items) }) {
                    MenuButton(label: picked(known), items: items, opener: libraries)
                }
            }
            let qualities = ServerQuality.allCases.map { q in MenuButton.MenuItem(title: tr(q.label), on: q == server.quality) { servers.change(server) { $0.quality = q } } }
            SettingLine(id: "\(id).quality", title: tr("Streaming quality"),
                        desc: tr("Caps what Harbor asks {name} to send. Original streams the file exactly as it is stored.", ["name": server.name]), press: { quality.open(qualities) }) {
                MenuButton(label: tr(server.quality.label), items: qualities, opener: quality)
            }
            let when = schedules
            SettingLine(id: "\(id).refresh", title: tr("Refresh this library"),
                        desc: tr("How often Harbor re-reads the library index from {name}. Manual only refreshes when you press Sync now.", ["name": server.name]), press: { refresh.open(when) }) {
                MenuButton(label: when.first(where: \.on)?.title ?? "", items: when, opener: refresh)
            }
            if server.refresh == .custom {
                SettingLine(id: "\(id).every", title: tr("Refresh every"), desc: tr("How often Harbor re-reads this library automatically."), step: { set(server.every.0 + $0) }) {
                    HStack(spacing: 10) {
                        NumberField(value: server.every.0, range: 1...9999, set: set)
                        MenuButton(label: Self.name(server.every.1), items: ServerConnection.Unit.allCases.map { u in
                            .init(title: Self.name(u), on: u == server.every.1) { servers.change(server) { $0.every = ($0.every.0, u) } }
                        }, opener: unit)
                    }
                }
            }
        }
    }

    // MARK: How it stands

    private var step: ServerSyncStep? { servers.syncing[server.id] }

    private var status: some View {
        let state = servers.state(server)
        return HStack(spacing: 7) {
            Circle().fill(state == .active ? Color(hex: 0x4CB26B) : state == .checking ? Theme.inkSubtle : Theme.edge).frame(width: 8, height: 8)
            Text(state == .active ? tr("Active") : state == .checking ? tr("Checking…") : tr("Not active")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
        }
        .fixedSize()
        .animation(Motion.quick, value: state)
    }

    private var about: String {
        var lines = ["\(server.provider.label) · \(server.origin)"]
        if let step {
            let at = step.total > 0 ? " · \(step.processed.formatted()) / \(step.total.formatted())" : ""
            lines.append((step.library ?? tr("Connecting…")) + at)
        } else if let last = server.lastSync {
            lines.append(last.ok ? Self.summary(last) : last.message)
        }
        return lines.joined(separator: "\n")
    }

    /// The stored summary is in English, for the app that shows it as it is.
    static func summary(_ r: ServerConnection.SyncResult) -> String {
        let n = r.message.split(separator: "·").compactMap { Int($0.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }) }
        let day = Date(timeIntervalSince1970: Double(r.at) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: Words.current.language)))
        guard n.count == 7 else { return day }
        var parts = [tr("Movies") + " \(n[0].formatted())", tr("Shows") + " \(n[1].formatted())", tr("Episodes") + " \(n[2].formatted())"]
        if n[3] > 0 { parts.append(tr("Versions") + " \(n[3].formatted())") }
        if n[4] > 0 { parts.append(tr("Duplicates") + " \(n[4].formatted())") }
        if n[5] > 0 { parts.append(tr("Unmatched") + " \(n[5].formatted())") }
        return (parts + [day]).joined(separator: " · ")
    }

    // MARK: What can be done with it

    private func sync() { Task { [servers, server] in await servers.read(server) } }

    private var actions: [MenuButton.MenuItem] {
        let model = model, server = server
        var out: [MenuButton.MenuItem] = []
        if step == nil, server.enabled { out.append(.init(title: tr("Sync now")) { sync() }) }
        out.append(.init(title: tr("Edit")) { model.connectServer(server) })
        out.append(.init(title: server.enabled ? tr("Disable") : tr("Enable")) { model.servers.change(server) { $0.enabled.toggle() } })
        if step == nil {
            out.append(.init(title: tr("Remove")) {
                model.center.confirm(tr("Remove {name}?", ["name": server.name]),
                                     tr("Cached titles from this server will also be removed. Your media on the server will not be changed."), tr("Remove server")) {
                    await model.servers.remove(server)
                }
            })
        }
        return out
    }

    private func picked(_ known: [ServerLibrary]) -> String {
        guard let some = server.libraries else { return tr("All libraries") }
        let on = known.filter { some.contains($0.id) }
        return on.count == known.count ? tr("All libraries") : on.count == 1 ? on[0].name : "\(on.count) / \(known.count)"
    }

    private func choices(_ known: [ServerLibrary]) -> [MenuButton.MenuItem] {
        let on = server.libraries.map { some in known.filter { some.contains($0.id) }.map(\.id) } ?? known.map(\.id)
        return [.init(title: tr("All libraries"), on: on.count == known.count) { servers.choose(nil, of: server) }] + known.map { l in
            .init(title: l.name, on: on.contains(l.id)) {
                let next = known.map(\.id).filter { $0 == l.id ? !on.contains($0) : on.contains($0) }
                // None at all would be a server switched off: that is another button.
                if !next.isEmpty { servers.choose(next.count == known.count ? nil : next, of: server) }
            }
        }
    }

    private var schedules: [MenuButton.MenuItem] {
        [(ServerConnection.Refresh.daily, tr("Daily")), (.launch, tr("Every launch")), (.custom, tr("Every…")), (.manual, tr("Manual"))].map { r, label in
            .init(title: label, on: server.refresh == r) { servers.change(server) { $0.refresh = r } }
        }
    }

    private func set(_ n: Int) { servers.change(server) { $0.every = (n, $0.every.1) } }

    private static func name(_ u: ServerConnection.Unit) -> String {
        switch u {
        case .minutes: tr("Minutes")
        case .hours: tr("Hours")
        case .days: tr("Days")
        case .weeks: tr("Weeks")
        }
    }
}

/// A whole number typed or stepped.
struct NumberField: View {
    let value: Int
    let range: ClosedRange<Int>
    let set: (Int) -> Void
    @State private var draft = ""
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        SettingField(placeholder: "\(value)", text: $draft, width: 76, focus: $typing, submit: { typing = false; leave() })
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .onAppear { draft = "\(value)" }
            .onChange(of: value) { _, v in if !typing { draft = "\(v)" } }
            .onChange(of: typing) { _, on in if !on { keep() } }
    }

    private func keep() {
        let n = Int(draft.trimmingCharacters(in: .whitespaces)).map { min(max($0, range.lowerBound), range.upperBound) } ?? value
        draft = "\(n)"
        if n != value { set(n) }
    }
}

/// Which kind of server it is, by its initial in its own colour.
struct ServerMark: View {
    let provider: ServerProvider
    var size: CGFloat = 38

    private var color: Color {
        switch provider {
        case .jellyfin: Color(hex: 0xAA5CC3)
        case .emby: Color(hex: 0x52B54B)
        case .plex: Color(hex: 0xE5A00D)
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24).fill(Theme.elevated).frame(width: size, height: size)
            .overlay { Text(provider.label.prefix(1)).font(.system(size: size * 0.46, weight: .heavy, design: .rounded)).foregroundStyle(color) }
            .accessibilityLabel(provider.label)
    }
}

// MARK: Connecting

/// Connects a server, or says where one already connected stands now.
private struct ServerEditor: View {
    let model: AppModel
    let profile: String
    let existing: ServerConnection?
    let close: () -> Void

    enum Plex { case idle, opening, waiting, ready }

    @State private var provider = ServerProvider.jellyfin
    @State private var address = ""
    @State private var name = ""
    @State private var username = ""
    @State private var password = ""
    @State private var token = ""
    @State private var plex = Plex.idle
    @State private var error: String?
    @State private var connecting: Task<Void, Never>?
    @State private var signingIn: Task<Void, Never>?
    @State private var help = false
    @FocusState private var onAddress: Bool
    @FocusState private var onName: Bool
    @FocusState private var onUser: Bool
    @FocusState private var onPassword: Bool
    @FocusState private var onToken: Bool

    private var busy: Bool { connecting != nil }
    private var can: Bool { !busy && !address.trimmingCharacters(in: .whitespaces).isEmpty && (existing != nil || provider != .plex || !token.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: existing == nil ? tr("Connect home server") : tr("Edit home server"),
                       text: tr("Harbor tries HTTP, HTTPS, reverse proxies, and the provider's default port. Credentials are stored separately."))
            if existing == nil {
                Segments(options: ServerProvider.allCases.map { ($0, $0.label) }, picked: provider) { pick($0) }.disabled(busy)
                if provider == .plex { plexSignIn }
            }
            field(tr("Server address")) {
                SettingField(placeholder: provider.addressHint, text: $address, width: Self.width, focus: $onAddress, submit: save)
                    .environment(\.layoutDirection, .leftToRight).autocorrectionDisabled()
            }
            field(tr("Display name")) { SettingField(placeholder: provider.label, text: $name, width: Self.width, focus: $onName, submit: save) }
            if existing == nil {
                if provider == .plex {
                    accessToken
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        field(tr("Username")) {
                            SettingField(placeholder: tr("Server username"), text: $username, width: Self.half, focus: $onUser, submit: { onPassword = true }).textContentType(.username)
                        }
                        field(tr("Password")) { SettingField(placeholder: tr("Server password"), text: $password, secure: true, width: Self.half, focus: $onPassword, submit: save) }
                    }
                }
            }
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Connecting…") : existing == nil ? tr("Connect and sync") : tr("Save and sync"), action: save).buttonStyle(.settingMain).disabled(!can)
            }
        }
        .frame(width: Self.width)
        .animation(Motion.quick, value: provider)
        .animation(Motion.quick, value: plex)
        .animation(Motion.quick, value: error)
        .onAppear { if let existing { provider = existing.provider; address = existing.origin; name = existing.name } }
        .task { onAddress = true; try? await Task.sleep(for: .milliseconds(120)); onAddress = true }
        .onDisappear { connecting?.cancel(); signingIn?.cancel() }
    }

    private static let width: CGFloat = 480
    private static let half: CGFloat = 233

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
            content()
        }
    }

    private func pick(_ p: ServerProvider) {
        signingIn?.cancel()
        provider = p
        username = ""; password = ""; token = ""
        plex = .idle
        error = nil
    }

    // MARK: Plex

    private var plexSignIn: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Recommended: sign in with Plex")).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                Text(tr("Harbor opens Plex in your browser. Your Plex password is never entered in Harbor.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button(plex == .opening ? tr("Opening browser…") : plex == .waiting ? tr("Waiting for Plex…") : plex == .ready ? tr("Sign in again") : tr("Sign in with Plex"), action: browser)
                    .buttonStyle(.setting).disabled(busy || plex == .opening || plex == .waiting)
                if plex == .opening || plex == .waiting {
                    Button(tr("common.cancel")) { signingIn?.cancel(); plex = .idle }.buttonStyle(.setting).transition(.opacity)
                }
                if plex == .ready {
                    Text(address.isEmpty ? tr("Signed in. Enter your server address below.") : tr("Signed in")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true).transition(.opacity)
                }
            }
        }
    }

    private var accessToken: some View {
        field(tr("Advanced: use an access token")) {
            HStack(spacing: 8) {
                SettingField(placeholder: tr("Paste your Plex token"), text: $token, secure: true, width: Self.width - 38, focus: $onToken, submit: save)
                SettingIcon(symbol: "questionmark.circle", label: tr("How to find a Plex access token")) { help.toggle() }
                    .panelPopover(isPresented: $help) { TokenHelp() }
            }
        }
    }

    private func browser() {
        signingIn?.cancel()
        error = nil
        plex = .opening
        signingIn = Task {
            do {
                let found = try await model.signInToPlex(profile) { plex = .waiting }
                guard !Task.isCancelled else { return }
                if let s = found.first {
                    token = s.token
                    // Its address comes with it: typed only where another is meant.
                    if address.isEmpty { address = s.origin }
                    if name.isEmpty { name = s.name }
                    plex = .ready
                } else {
                    plex = .idle
                    error = tr("Plex sign-in succeeded, but no server credential was returned.")
                }
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                plex = .idle
                self.error = (error as? ServerError ?? .unreachable) == .unreachable ? tr("Couldn't reach Plex. Check your connection and try again.") : (error as? ServerError)?.text
            }
        }
    }

    private func save() {
        guard can else { return }
        error = nil
        let servers = model.servers, given = name.trimmingCharacters(in: .whitespaces)
        connecting = Task {
            do {
                if let existing {
                    let origin = try await servers.way.find(existing, address: address)
                    try Task.checkCancellation()
                    servers.change(existing) { $0.origin = origin; if !given.isEmpty { $0.name = given } }
                    if let now = servers.connections.first(where: { $0.id == existing.id }) { Task { await servers.read(now) } }
                } else {
                    let (origin, who) = try await servers.way.signIn(provider, address: address, .init(username: username, password: password, token: token))
                    try Task.checkCancellation()
                    // The profile may have been left while the server took its time.
                    guard model.active?.syncId == profile else { return }
                    let spare = who.userName.flatMap { $0.isEmpty ? nil : $0 } ?? provider.label
                    servers.add(ServerConnection(profile: profile, provider: provider, name: given.isEmpty ? spare : given, origin: origin, userId: who.userId,
                                                 priority: servers.connections.count), token: who.token)
                }
                close()
            } catch {
                guard !Task.isCancelled else { return }
                connecting = nil
                let what = error as? ServerError ?? .notFound
                self.error = what.text
                // Back to the field to mend, which the keyboard has left with Return or the button.
                switch what {
                case .status(401), .status(403):
                    if existing != nil { onAddress = true } else if provider == .plex { onToken = true } else { onPassword = true }
                default: onAddress = true
                }
            }
        }
    }
}

/// Where Plex shows a token, for who would rather not sign in here.
private struct TokenHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array([tr("Sign in to Plex Web."), tr("Open a library item and view its XML."), tr("Copy the X-Plex-Token value from the XML page URL.")].enumerated()), id: \.offset) { i, line in
                    Text("\(i + 1). \(line)")
                }
            }
            Text(tr("This token can be temporary. Sign in with Plex is recommended."))
            Button(tr("Official Plex token instructions")) {
                NSWorkspace.shared.open(URL(string: "https://support.plex.tv/articles/204059436-finding-an-authentication-token-x-plex-token/")!)
            }
            .buttonStyle(.setting)
        }
        .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding(18)
    }
}

extension AppModel {
    /// `waiting` once Plex's page is open. Against a stand-in no page is opened.
    func signInToPlex(_ profile: String, waiting: @escaping @MainActor () -> Void) async throws -> [PlexSignIn.Server] {
        let tested = environment["HARBOR_DEV_OUTSIDE"]?.isEmpty == false
        return try await PlexSignIn(profile: profile, secrets: secrets, http: OutsideHTTP(environment, over: ServerNetwork())).run { url in
            await MainActor.run {
                if !tested { NSWorkspace.shared.open(url) }
                waiting()
            }
        }
    }
}
