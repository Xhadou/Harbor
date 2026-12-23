import AppKit
import HarborKit
import SwiftUI

/// Settings › Account › Harbor account: this Mac's key, the account's devices, signing out, and
/// deleting it (harbor-account-panel.tsx, active-sessions.tsx, vault-unlock-card.tsx).
struct HarborAccountPart: View {
    let model: AppModel
    @State private var sessions: SessionList?
    @State private var leaving = false

    var body: some View {
        if model.allows(.harborAccount) {
            VStack(alignment: .leading, spacing: 34) {
                me
                key
                devices
                if model.allows(.deleteAccount) {
                    SettingLines {
                        SettingLine(id: "harbor.delete", title: tr("Delete Harbor account"), desc: tr("Removes the account and everything stored with it."), danger: true, press: delete) {
                            Button(tr("Delete"), action: delete).buttonStyle(.settingDanger)
                        }
                    }
                }
            }
            .task(id: model.username) { await read() }
        } else {
            Restricted(model: model, text: tr("Harbor master cloud account management is restricted to the primary profile."))
        }
    }

    /// Who is signed in, large (account-identity-card.tsx).
    private var me: some View {
        let name = model.username ?? ""
        return HStack(spacing: 20) {
            HarborMark(size: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "@\(name.lowercased())").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                    .environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 8) {
                    Circle().fill(Theme.success).frame(width: 6, height: 6)
                    Text(tr("Signed in as {username}", ["username": name])).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            Button(leaving ? tr("Working…") : tr("Sign out"), action: signOut).buttonStyle(.settingDanger).disabled(leaving)
        }
        .padding(.vertical, 6)
    }

    // MARK: The key

    @ViewBuilder private var key: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.vaultStatus {
            case .off:
                SettingLines {
                    SettingLine(id: "harbor.on", title: tr("Bring your sign-ins to your other devices"),
                                desc: tr("Harbor locks your Stremio sign-ins and keys with a key only your devices hold, so Harbor's server can't read them."), press: turnOn) {
                        Button(tr("Turn on"), action: turnOn).buttonStyle(.settingMain)
                    }
                }
            case .locked:
                SettingHeading(title: tr("This device needs your key"),
                               subtitle: tr("Approve it from a device that already has your sign-ins, or use your recovery key."))
                SettingLines {
                    SettingLine(id: "harbor.approve", title: tr("Approve from another device"), press: approve) { Chevron() }
                    SettingLine(id: "harbor.recover", title: tr("Use recovery key"), press: recover) { Chevron() }
                    SettingLine(id: "harbor.password", title: tr("Use your Harbor password"),
                                desc: tr("Type it once and your sign-ins follow you to your other devices. The password itself is never sent."), press: usePassword) { Chevron() }
                }
            case .ready:
                SettingLines {
                    let desk = model.watching, sync = { Task { await desk.syncNow() } }
                    SettingLine(id: "harbor.sync", title: tr("Sync"), desc: desk.standing, press: { _ = sync() }) {
                        Button(desk.pushing ? tr("Syncing…") : tr("Sync now")) { _ = sync() }.buttonStyle(.setting).disabled(desk.pushing)
                    }
                    .task { await desk.count() }
                    SettingLine(id: "harbor.add", title: tr("Add a device"), desc: tr("Type the code the new device shows."), press: addDevice) { Chevron() }
                    SettingLine(id: "harbor.newkey", title: tr("New recovery key"),
                                desc: tr("Save it in a password manager or write it down. Harbor can't show it again, and it's the way back in if none of your devices are around."),
                                press: newKey) { Chevron() }
                }
            }
        }
    }

    private func turnOn() {
        let model = model
        Task {
            do {
                if let code = try await model.vault.setUp() { Self.show(code, model) }
                await model.refreshAccount()
            } catch { Self.unreachable(model) }
        }
    }

    private func newKey() {
        let model = model
        Task {
            do {
                if let code = try await model.vault.newRecoveryKey() { Self.show(code, model) }
            } catch { Self.unreachable(model) }
        }
    }

    private static func show(_ code: String, _ model: AppModel) {
        model.center.ask(letsGo: false) { close in RecoveryKeyDialog(code: code, close: close) }
    }

    private static func unreachable(_ model: AppModel) {
        model.center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
    }

    private func addDevice() {
        let model = model
        model.center.ask { close in
            CodeDialog(title: tr("Add a device"), text: tr("Type the code the new device shows."), placeholder: tr("Code"), secure: false, go: { typed in
                do {
                    // The new device may only just have asked.
                    for attempt in 0..<4 {
                        if attempt > 0 { try await Task.sleep(for: .seconds(2.5)) }
                        guard try await model.vault.approveLink(typed) != nil else { continue }
                        model.center.say(tr("Sent. The other device finishes on its own."))
                        return nil
                    }
                    return tr("No device is asking with that code yet. Check it and try again.")
                } catch { return tr("Couldn't reach Harbor. Check your connection and try again.") }
            }, close: close)
        }
    }

    private func recover() {
        let model = model
        model.center.ask { close in
            CodeDialog(title: tr("Use recovery key"), text: nil, placeholder: tr("Recovery key"), secure: false, go: { typed in
                guard await model.vault.unlockWithRecovery(typed) else { return tr("That recovery key didn't work.") }
                await model.unlocked()
                return nil
            }, close: close)
        }
    }

    private func usePassword() {
        let model = model
        model.center.ask { close in
            CodeDialog(title: tr("Use your Harbor password"),
                       text: tr("Type it once and your sign-ins follow you to your other devices. The password itself is never sent."),
                       placeholder: tr("Your password"), secure: true, go: { await model.unlockWithPassword($0) }, close: close)
        }
    }

    private func approve() {
        let model = model
        model.center.ask { close in LinkDialog(model: model, close: close) }
    }

    // MARK: Devices

    private var devices: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: tr("Active sessions"))
            if let sessions {
                SettingLines {
                    ForEach(sessions.sessions.filter(\.current)) { line($0) }
                    let newer = Set(sessions.sessions.filter(\.endable).map(\.id))
                    if !newer.isEmpty {
                        SettingLine(id: "session.all", title: tr("Sign out all newer sessions"),
                                    desc: tr("Signs out every device that signed in after this one. Only a device that was here first can sign another out."), press: { end(newer, nil) }) {
                            Button(tr("Sign out")) { end(newer, nil) }.buttonStyle(.settingDanger)
                        }
                    }
                    ForEach(sessions.sessions.filter { !$0.current }) { line($0) }
                    if sessions.sessions.count < 2 { SettingLine(id: "session.none", title: tr("No other devices are signed in.")) { EmptyView() } }
                    autoEnd(sessions.autoEndDays)
                }
            } else {
                ProgressView().controlSize(.small).padding(.vertical, 18)
            }
        }
    }

    private func line(_ s: SessionInfo) -> some View {
        let rename: (() -> Void)? = s.current ? { self.rename(s) } : nil
        return SettingLine(id: "session.\(s.id)", title: s.name.isEmpty ? s.app : s.name, desc: about(s), press: rename) {
            Image(systemName: s.symbol).font(.system(size: 20, weight: .light)).foregroundStyle(Theme.inkMuted).frame(width: 30)
        } control: {
            if s.current {
                Button(tr("Rename")) { self.rename(s) }.buttonStyle(.setting)
            } else if s.endable {
                Button(tr("Sign out")) { end([s.id], s.name) }.buttonStyle(.setting)
            } else {
                Text(tr("Signed in before this device")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
            }
        }
    }

    @State private var opener = MenuOpener()
    private static let spans: [(days: Int, label: String)] = [
        (7, trKey("1 week")), (30, trKey("1 month")), (90, trKey("3 months")), (180, trKey("6 months")), (365, trKey("1 year")),
    ]

    private func autoEnd(_ days: Int) -> some View {
        let items = Self.spans.map { s in MenuButton.MenuItem(title: tr(s.label), on: s.days == days) { setAutoEnd(s.days) } }
        return SettingLine(id: "session.auto", title: tr("Automatically sign out old sessions"), desc: tr("If inactive for"), press: { opener.open(items) }, step: { by in
            guard let i = Self.spans.firstIndex(where: { $0.days == days }), Self.spans.indices.contains(i + by) else { return }
            setAutoEnd(Self.spans[i + by].days)
        }) {
            MenuButton(label: tr(Self.spans.first { $0.days == days }?.label ?? "6 months"), items: items, opener: opener)
        }
    }

    private func setAutoEnd(_ days: Int) {
        sessions?.autoEndDays = days
        let model = model
        Task { do { try await model.sessions.setAutoEnd(days: days) } catch { Self.unreachable(model); await read() } }
    }

    private func about(_ s: SessionInfo) -> String {
        let when = s.current ? tr("online") : s.seen(now: Date(), language: model.language)
        return [[s.app, s.os].filter { !$0.isEmpty }.joined(separator: ", "), when].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func read() async {
        guard let state = try? await model.harbor.state() else { return }
        let list = await model.sessions.list(state)
        withAnimation(Motion.quick) { sessions = list }
    }

    private func rename(_ s: SessionInfo) {
        let model = model
        model.center.ask { close in
            NameDialog(title: tr("Device name"), placeholder: tr("Device name"), text: s.name, action: tr("common.save"), go: { typed in
                do { try await model.sessions.rename(typed); await read() } catch { Self.unreachable(model) }
            }, close: close, blankAllowed: true)
        }
    }

    private func end(_ ids: Set<String>, _ name: String?) {
        let model = model
        model.center.confirm(name.map { $0.isEmpty ? tr("Sign out") : $0 } ?? tr("Sign out all newer sessions"),
                             name == nil ? tr("Signs out every device that signed in after this one. Only a device that was here first can sign another out.") : "",
                             tr("Sign out")) {
            do { try await model.sessions.end(ids); await read() } catch { Self.unreachable(model) }
        }
    }

    // MARK: Leaving

    private func signOut() {
        leaving = true
        let model = model
        Task { await model.signOut(); leaving = false }
    }

    private func delete() {
        let model = model
        model.center.ask { close in
            CodeDialog(title: tr("Delete Harbor account"), text: tr(
                "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this Mac, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.",
                ["username": model.username ?? ""]), placeholder: tr("Password"), secure: true, action: tr("Delete"), danger: true,
                go: { await model.deleteAccount(password: $0) }, close: close)
        }
    }
}

extension AppModel {
    /// This Mac just got the vault's key: what it seals can be read now.
    func unlocked() async {
        await refreshAccount()
        refreshHome()
    }

    enum Linked { case done, expired, unreachable, left }

    /// Asks the account's other devices for the key, `shown` getting the code to type there, and
    /// waits for one to hand it over.
    func link(shown: (String) -> Void) async -> Linked {
        do { shown(try await vault.requestLink(name: "Mac")) } catch { return .unreachable }
        let until = Date().addingTimeInterval(Double(Vault.codeLifetimeMs) / 1000)
        while Date() < until, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, (try? await vault.checkLink()) == true {
                await unlocked()
                return .done
            }
        }
        // On a task of its own: this one may have been called off.
        await Task { [vault] in _ = try? await vault.cancelLink() }.value
        return Task.isCancelled ? .left : .expired
    }

    func unlockWithPassword(_ password: String) async -> String? {
        guard let name = harbor.username else { return tr("Something went wrong. Try again.") }
        do {
            await vault.rememberPasswordKey(try await harbor.signIn(username: name, password: password))
            await unlocked()
            return vaultStatus == .ready ? nil : tr("This device needs your key")
        } catch {
            return (error as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.")
        }
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle) }
}

/// A page only the primary's profile, or one it lets in, may use.
struct Restricted: View {
    let model: AppModel
    let text: String

    var body: some View {
        SettingLines {
            SettingLine(id: "restricted", title: tr("Accessible for primary profile"), desc: text, press: model.switchProfile) {
                Image(systemName: "lock").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.inkMuted).frame(width: 30)
            } control: {
                Button(tr("Switch profile"), action: model.switchProfile).buttonStyle(.setting)
            }
        }
    }
}

/// One thing typed and checked: a code, a key, a password. `go` answers with what is wrong with it.
struct CodeDialog: View {
    let title: String
    let text: String?
    let placeholder: String
    let secure: Bool
    var action = tr("Confirm")
    var danger = false
    let go: (String) async -> String?
    let close: () -> Void
    @State private var draft = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: title, text: text)
            SettingField(placeholder: placeholder, text: $draft, secure: secure, width: 420, focus: $focused, submit: send)
            if let error {
                Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : action, action: send).buttonStyle(SettingButtonStyle(main: !danger, danger: danger)).disabled(busy || draft.isEmpty)
            }
        }
        .frame(width: 420)
        .animation(Motion.quick, value: error)
        .task { focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private func send() {
        guard !busy, !draft.isEmpty else { return }
        busy = true
        error = nil
        Task {
            error = await go(draft)
            busy = false
            if error == nil { close() }
        }
    }
}

/// The new recovery key, shown this once.
private struct RecoveryKeyDialog: View {
    let code: String
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: tr("Your recovery key"),
                       text: tr("Save it in a password manager or write it down. Harbor can't show it again, and it's the way back in if none of your devices are around."))
            Text(code).font(.system(size: 18, weight: .medium, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled)
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .background(Theme.fillWell, in: .rect(cornerRadius: 12))
                .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 10) {
                Spacer()
                Button(copied ? tr("Copied") : tr("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                }
                .buttonStyle(.setting)
                Button(tr("I've saved it"), action: close).buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 440)
    }
}

/// This Mac asking the account's other devices for the key, with the code to type there.
private struct LinkDialog: View {
    let model: AppModel
    let close: () -> Void
    @State private var code: String?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: tr("Approve from another device"),
                       text: tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:"))
            ZStack {
                if let code {
                    Text(code).font(.system(size: 26, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .environment(\.layoutDirection, .leftToRight)
                } else if !failed { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity).frame(height: 64)
            .background(Theme.fillWell, in: .rect(cornerRadius: 12))
            HStack(spacing: 10) {
                if failed {
                    Text(tr("Couldn't reach Harbor. Check your connection and try again.")).font(.system(size: 13)).foregroundStyle(Theme.danger)
                } else {
                    ProgressView().controlSize(.mini)
                    Text(tr("Waiting for your other device…")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                }
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
            }
        }
        .frame(width: 440)
        .task {
            switch await model.link(shown: { code = $0 }) {
            case .done, .expired: close()
            case .unreachable: failed = true
            case .left: break
            }
        }
    }
}
