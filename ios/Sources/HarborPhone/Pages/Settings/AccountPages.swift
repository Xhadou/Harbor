import HarborKit
import SwiftUI

/// The Harbor account: what it holds, the devices it is on, leaving it.
struct HarborPage: View {
    @Environment(AppModel.self) private var app
    @State private var sessions: SessionList?
    @State private var lost = false
    @State private var ask: Ask?
    @State private var unlocks = false

    var body: some View {
        List {
            if app.allows(.harborAccount) {
                Section { if let name = app.username { Line("@" + name.lowercased(), tr("Harbor account")) } else { Line(tr("Harbor account")) } }
                key
                devices
                Section { WorkRow(title: tr("Sign out"), danger: true) { app.askToSignOut() } } footer: { Foot(tr("Profiles and what they watched are hidden on this device until the same account signs in again.")) }
                if app.allows(.deleteAccount) { Section { Button(action: delete) { Line(tr("Delete Harbor account"), danger: true) } } }
            } else { Restricted(text: tr("Harbor master cloud account management is restricted to the primary profile.")) }
        }
        .settingsList().navigationTitle(tr("Harbor account"))
        .animation(Motion.quick, value: app.vaultStatus)
        .task(id: app.username) { await read() }
        .refreshable { await read() }
        .onChange(of: TvDesk.shared.finished) { Task { await read() } }
        .asks(for: $ask)
        .sheet(isPresented: $unlocks) { PadPage { KeyStep(skips: false) { unlocks = false } }.environment(app).presentationDragIndicator(.visible) }
    }

    // MARK: Its key

    @ViewBuilder private var key: some View {
        switch app.vaultStatus {
        case .off:
            Section { WorkRow(title: tr("Turn on")) { await app.turnVaultOn() } } header: { Text(tr("Bring your sign-ins to your other devices")) } footer: {
                Foot(tr("Harbor locks your sign-ins and keys with a key only your devices hold, so Harbor's server can't read them."))
            }
            Section { tv }
        case .locked:
            Section {
                Button { unlocks = true } label: { Line(tr("Approve from another device")) }
                Button {
                    let app = app
                    ask = Ask(title: tr("Use your Harbor password"), text: tr("Type it once and your sign-ins follow you to your other devices. The password itself is never sent."), hint: tr("Your password"), secure: true, action: tr("Confirm")) { await app.unlockWithPassword($0) }
                } label: { Line(tr("Use your Harbor password")) }
            } header: { Text(tr("This device needs your key")) } footer: { Foot(tr("Approve it from a device that already has your sign-ins, or use your recovery key.")) }
            Section { tv }
        case .ready:
            let unsaved = app.extras.recoveryKeys.unsaved
            if unsaved { Section { WorkRow(title: tr("Make a new recovery key")) { await app.newRecoveryKey() } } footer: { Foot(tr(RecoveryKeys.lost)) } }
            Section {
                WorkRow(title: tr("Sync now"), text: app.watching.standing) { await app.watching.syncNow() }.task { await app.watching.count() }
                Button(action: add) { Line(tr("Add a device"), tr("Type the code the new device shows.")) }
                tv
                if !unsaved { WorkRow(title: tr("New recovery key")) { await app.newRecoveryKey() } }
            }
        }
    }

    private var tv: some View { Button { TvDesk.shared.scan() } label: { Line(tr("Set up a TV"), tr("Open Harbor on your TV, then scan the code it shows.")) } }

    private func add() {
        let app = app
        ask = Ask(title: tr("Add a device"), text: tr("Type the code the new device shows."), hint: tr("Code"), action: tr("Confirm")) { typed in
            do {
                // The new device may only just have asked.
                for attempt in 0..<4 {
                    if attempt > 0 { try await Task.sleep(for: .seconds(2.5)) }
                    guard try await app.vault.approveLink(typed) != nil else { continue }
                    app.center.say(tr("Sent. The other device finishes on its own."))
                    return nil
                }
                return tr("No device is asking with that code yet. Check it and try again.")
            } catch { return tr("Couldn't reach Harbor. Check your connection and try again.") }
        }
    }

    // MARK: Devices

    private static let spans: [(days: Int, label: String)] = [(7, trKey("1 week")), (30, trKey("1 month")), (90, trKey("3 months")), (180, trKey("6 months")), (365, trKey("1 year"))]

    @ViewBuilder private var devices: some View {
        Section {
            if let s = sessions {
                ForEach(s.sessions.filter(\.current) + s.sessions.filter { !$0.current }) { line($0) }
                Picker(tr("Automatically sign out old sessions"), selection: Binding { s.autoEndDays } set: { days in
                    sessions?.autoEndDays = days
                    Task { do { try await app.sessions.setAutoEnd(days: days) } catch { app.unreachable(); await read() } }
                }) {
                    ForEach(Self.spans.contains { $0.days == s.autoEndDays } ? Self.spans : Self.spans + [(s.autoEndDays, "\(s.autoEndDays)")], id: \.days) { Text(tr($0.label)).tag($0.days) }
                }
                .beside(tr("Automatically sign out old sessions"))
            } else if lost { Button { Task { await read() } } label: { Line(tr("Try again"), tr("Couldn't reach Harbor. Check your connection and try again.")) } } else { ProgressView().frame(maxWidth: .infinity) }
        } header: { Text(tr("Active sessions")) }
        if let newer = sessions.map({ Set($0.sessions.filter(\.endable).map(\.id)) }), newer.count > 1 {
            Section { Button { end(newer, nil) } label: { Line(tr("Sign out all newer sessions"), danger: true) } } footer: { Foot(tr("Signs out every device that signed in after this one. Only a device that was here first can sign another out.")) }
        }
    }

    private func line(_ s: SessionInfo) -> some View {
        let name = s.name.isEmpty ? s.app : s.name, when = s.current ? tr("online") : s.seen(now: Date(), language: app.language)
        let about = [[s.app, s.os].filter { !$0.isEmpty }.joined(separator: ", "), when].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: 14) {
            Image(systemName: s.os.hasPrefix("iOS") ? "iphone" : s.symbol).font(.title3).foregroundStyle(Theme.inkMuted).frame(width: 30).accessibilityHidden(true)
            Line(name, about)
            if s.current {
                Button {
                    let app = app
                    ask = Ask(title: tr("Device name"), hint: tr("Device name"), start: s.name, blank: true) { typed in
                        do { try await app.sessions.rename(typed); await read(); return nil } catch { return tr("Couldn't reach Harbor. Check your connection and try again.") }
                    }
                } label: { word(tr("Rename")) }
            } else if s.endable { Button { end([s.id], "\(name) · \(about)") } label: { word(tr("Sign out")) } }
        }
        .buttonStyle(.borderless).foregroundStyle(Theme.ink)
    }

    private func word(_ w: String) -> some View { Text(w).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }

    private func end(_ ids: Set<String>, _ one: String?) {
        let app = app
        app.center.confirm(one == nil ? tr("Sign out all newer sessions") : tr("Sign out"), one ?? tr("Signs out every device that signed in after this one. Only a device that was here first can sign another out."), tr("Sign out")) {
            do { try await app.sessions.end(ids); await read() } catch { app.unreachable() }
        }
    }

    private func read() async {
        guard app.allows(.harborAccount) else { return }
        guard let state = try? await app.harbor.state() else { return withAnimation(Motion.quick) { lost = sessions == nil } }
        let list = await app.sessions.list(state)
        withAnimation(Motion.quick) { sessions = list; lost = false }
    }

    private func delete() {
        let app = app
        ask = Ask(title: tr("Delete Harbor account"),
                  text: tr("This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this device, and your other devices are signed out. Stremio and your other services keep what they have.", ["username": app.username ?? ""]),
                  hint: tr("Password"), secure: true, action: tr("Delete"), danger: true) { await app.deleteAccount(password: $0) }
    }
}

/// A new recovery key over whatever is open, till it is said to be saved: over Settings, or the tabs once that is closed.
struct ShowsRecoveryKey: ViewModifier {
    let app: AppModel
    var when = true

    private struct Shown: Identifiable { let code: String; var id: String { code } }

    func body(content: Content) -> some View {
        let keys = app.extras.recoveryKeys
        content.sheet(item: Binding { when ? keys.fresh.map(Shown.init) : nil } set: { _ in }) { c in
            PadPage {
                VStack(spacing: 24) {
                    GateHead(symbol: "key.fill", title: tr("Your recovery key"), text: tr("Save it in a password manager or write it down. Harbor can't show it again, and it's the way back in if none of your devices are around."))
                    GateCodeBox(code: c.code, secret: true)
                    CopyButton(text: c.code, secret: true).buttonStyle(QuietWords())
                    MainButton(tr("I've saved it")) { keys.saved() }
                }
            }
            .hiddenAway().interactiveDismissDisabled()
        }
    }
}

extension AppModel {
    func unreachable() { center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true) }

    func askToSignOut() {
        center.confirm(tr("Sign out"), tr("Profiles and what they watched are hidden on this device until the same account signs in again."), tr("Sign out")) { [self] in await signOut() }
    }
}

// MARK: Stremio

/// What Stremio can bring in, and whose addons the profile uses. Without a login its library and addons live in its Harbor account.
struct StremioPage: View {
    @Environment(AppModel.self) private var app
    @State private var signs = false

    var body: some View {
        List {
            if let p = app.active, !p.kid || app.seesStremio {
                let sharing = p.shareWith.flatMap { id in app.profiles.first { $0.syncId == id } }
                if let main = app.primary, !p.isPrimary {
                    Section {
                        Picker(tr("Addons"), selection: Binding { sharing != nil } set: { app.share(p, with: $0 ? main : nil) }) {
                            Text(tr("Share with {name}", ["name": main.name])).tag(true)
                            Text(tr("Use its own addons")).tag(false)
                        }
                    } footer: { Foot(sharing == nil ? tr("This profile's addons are set up by themselves.") : tr("The same addons as the primary profile, and its Stremio account if it has one.")) }
                }
                if app.seesStremio {
                    if let user = app.center.stremioUser {
                        Section {
                            Line(tr("Signed in"), user["email"]?.text.map(Self.masked))
                            if sharing == nil { Button { signs = true } label: { Line(tr("Re-authenticate")) } }
                        }
                        if sharing == nil {
                            Section {
                                Button {
                                    let app = app
                                    app.center.confirm(tr("Sign out of Stremio"), tr("Stops syncing on this device. Your library stays safe in your Stremio account."), tr("Sign out")) { await app.signOutStremio(p) }
                                } label: { Line(tr("Sign out of Stremio"), danger: true) }
                            } footer: { Foot(tr("Stops syncing on this device. Your library stays safe in your Stremio account.")) }
                        }
                    } else if let sharing { Section { Line(tr("Not signed in"), tr("{name} hasn't signed in to Stremio yet.", ["name": sharing.name])) } } else {
                        Section { Button { signs = true } label: { Line(tr("Sign in with Stremio")) } } footer: { Foot(tr("Optional. Brings in your library, watchlist and addons, and keeps them in step with Stremio.")) }
                    }
                }
            } else { Restricted(text: tr("Addons and their install links are restricted to the primary profile.")) }
        }
        .settingsList().navigationTitle(tr("Import from Stremio")).animation(Motion.quick, value: app.center.stremioUser)
        .sheet(isPresented: $signs) { if let p = app.active { StremioSheet(profile: p).environment(app) } }
    }

    /// "v…t@…": enough to know which account it is.
    private static func masked(_ address: String) -> String {
        let parts = address.split(separator: "@", maxSplits: 1)
        guard parts.count == 2, let first = parts[0].first else { return "•••" }
        return "\(first)•••••@\(parts[1])"
    }
}

/// Signing in to Stremio: on its own page, which also takes Facebook and Apple accounts, or with an address here.
struct StremioSheet: View {
    let profile: Profile
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var browsing: Task<Void, Never>?
    /// Which try `browsing` is: one that was called off ends later, and must not end the next.
    @State private var turn = 0
    @State private var door = SignInDoor()
    @State private var error: String?
    @FocusState private var at: Field?
    private enum Field { case email, password }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: browse) { HStack { Line(tr("Sign in with Stremio")); if browsing != nil { ProgressView() } else { Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkSubtle) } } }.disabled(busy)
                } footer: { Foot(tr("Works with email, Facebook, and Apple accounts.")) }
                Section {
                    TextField(tr("Email"), text: $email).fieldSide().textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.next).focused($at, equals: .email).onSubmit { at = .password }
                    SecureField(tr("Password"), text: $password).fieldSide().textContentType(.password).submitLabel(.go).focused($at, equals: .password).onSubmit(send)
                    Button(action: send) { HStack { Line(tr("Sign in")); if busy { ProgressView() } } }.disabled(email.isEmpty || password.isEmpty || busy)
                } header: { Text(tr("or use email")) } footer: { if let error { Text(error).foregroundStyle(Theme.danger) } }
            }
            .settingsList().navigationTitle(tr("Sign in to Stremio"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
        .shows(page: $door.page)
        .onChange(of: door.page == nil) { _, shut in if shut { browsing?.cancel(); browsing = nil } }
        .onDisappear { browsing?.cancel() }
    }

    private func finish(_ why: String?) {
        busy = false
        withAnimation(Motion.quick) { error = why }
        if why == nil { password = ""; dismiss() }
    }

    private func send() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        busy = true; at = nil
        Task { finish(await app.signInStremio(profile, email: email, password: password)) }
    }

    private func browse() {
        guard browsing == nil else { return }
        error = nil
        turn += 1
        let mine = turn
        browsing = Task {
            do {
                let key = try await StremioBrowser.key { url in
                    Task {
                        await door.open(url)
                        guard door.page == nil, mine == turn else { return }
                        browsing?.cancel()
                        if door.failed { error = door.why }
                    }
                }
                browsing = nil; door.page = nil; busy = true
                finish(await app.signInStremio(profile, key: key))
            } catch is CancellationError {} catch StremioBrowser.Failed.tookTooLong { door.page = nil; error = tr("Timed out waiting for the browser. Try again.") } catch { door.page = nil; self.error = tr("Something went wrong. Try again.") }
            if mine == turn { browsing = nil }
        }
    }
}
