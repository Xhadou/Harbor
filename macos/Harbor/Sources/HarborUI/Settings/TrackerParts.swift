import AppKit
import HarborKit
import SwiftUI

/// Settings › Trackers: each service, whose sign-in the profile uses, and connecting its own
/// (tracker-connect.tsx, use-credential-source.ts).
struct TrackersPart: View {
    let model: AppModel

    /// MyAnimeList needs an app of this build's own; without one there is nothing to connect with.
    private var offered: [Tracker] {
        Tracker.allCases.filter { $0 != .mal || !BrowserSignIn.malClientId.isEmpty || model.center.connections[.mal]?.connected == true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            SettingLines {
                ForEach(offered, id: \.self) { t in TrackerLine(model: model, tracker: t) }
                PublicMetaLine(model: model)
            }
            if model.center.connections[.simkl]?.connected == true {
                SettingLines {
                    CatalogRow(model: model, row: SettingsRow(id: "simklScrobbleEnabled", label: trKey("Scrobble to Simkl")))
                }
            }
            if model.extras.sites.publicMetaState.connected { PublicMetaLines(model: model).transition(.opacity) }
        }
        .animation(Motion.quick, value: model.extras.sites.publicMetaState.connected)
        .task(id: model.active?.syncId) { await model.readConnections() }
    }
}

private struct TrackerLine: View {
    let model: AppModel
    let tracker: Tracker

    private static let about: [Tracker: String] = [
        .trakt: trKey("Track what you watch, bring in your watchlist, and see recommendations on Home. Connect with a short code at trakt.tv."),
        .simkl: trKey("Keep your movie, show, and anime lists in sync. Connect with a short code to update Simkl as you watch."),
        .mal: trKey("Bring your anime list into Harbor and update your episode count as you watch. Your existing progress is kept."),
        .aniList: trKey("Browse your anime lists in Harbor and update your episode progress as you watch. Sign in to AniList to connect."),
    ]

    var body: some View {
        let state = model.center.connections[tracker] ?? Connection(own: true, connected: false, name: nil)
        let other = model.isMain ? nil : model.primary
        SettingLine(id: "tracker.\(tracker.name)", title: tracker.label, desc: text(state), press: state.own ? { act(state) } : nil,
                    step: other == nil ? nil : { use($0 > 0) }) {
            HStack(spacing: 10) {
                if let other {
                    Segments(options: [(false, tr("Use {name}'s", ["name": other.name])), (true, tr("Use my own"))], picked: state.own, pick: use)
                }
                if state.own {
                    if state.connected {
                        Button(tr("Disconnect")) { act(state) }.buttonStyle(.setting)
                    } else {
                        Button(tr("Connect {service}", ["service": tracker.label])) { act(state) }.buttonStyle(.setting).disabled(!possible)
                    }
                }
            }
        }
    }

    /// MyAnimeList asks for an app of this build's own.
    private var possible: Bool { tracker != .mal || !BrowserSignIn.malClientId.isEmpty }

    private func text(_ state: Connection) -> String {
        if state.connected { return [tr("Connected"), state.name].compactMap { $0 }.joined(separator: " · ") }
        return state.own ? tr(Self.about[tracker] ?? "") : tr("Not connected")
    }

    private func use(_ own: Bool) {
        let model = model, key = tracker.key
        Task { await model.useOwn(key, own) }
    }

    private static let leaving: [Tracker: String] = [
        .trakt: trKey("Disconnect Trakt? Scrobbles and syncs will stop until you reconnect."),
        .simkl: trKey("Disconnect Simkl? Syncing will stop until you reconnect."),
        .mal: trKey("Disconnect MyAnimeList? Your progress will stop syncing until you reconnect."),
        .aniList: trKey("Disconnect AniList? Your lists will stop showing on the Anime page until you reconnect."),
    ]

    private func act(_ state: Connection) {
        let model = model, t = tracker
        if state.connected {
            model.center.confirm(tr("Disconnect"), tr(Self.leaving[t] ?? ""), tr("Disconnect")) { await model.disconnect(t) }
            return
        }
        guard possible else { return }
        switch t {
        case .trakt, .simkl: model.center.ask { close in DeviceCodeDialog(model: model, tracker: t, close: close) }
        case .mal:
            Task {
                guard let p = model.active else { return }
                do {
                    guard let answer = try await BrowserSignIn.mal(model.outside) else { return }
                    if let why = await model.trackers.signedIn(p.syncId, .mal, answer: answer) { model.center.say(tr(why), bad: true) }
                } catch { model.center.say(tr("Something went wrong. Try again."), bad: true) }
                await model.readConnections()
            }
        case .aniList:
            NSWorkspace.shared.open(BrowserSignIn.aniListPage)
            model.center.ask { close in
                CodeDialog(title: tr("Connect {service}", ["service": t.label]), text: tr("A browser tab opened on AniList. Approve Harbor there, then copy the address from the top of that tab (or the token, if it shows one) and paste it below."), placeholder: tr("Paste the address or token from AniList"), secure: true, go: { typed in
                    guard let p = model.active else { return nil }
                    let why = await model.trackers.signedIn(p.syncId, .aniList, answer: BrowserSignIn.aniListToken(typed))
                    await model.readConnections()
                    return why.map { tr($0) }
                }, close: close)
            }
        }
    }
}

/// The short code to type on the service's own page; closes itself once it has been.
private struct DeviceCodeDialog: View {
    let model: AppModel
    let tracker: Tracker
    let close: () -> Void
    @State private var code: DeviceCode?
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DialogText(title: tr("Connect {service}", ["service": tracker.label]), text: code == nil ? nil : tracker == .trakt ? tr("Waiting for you to authorize on trakt.tv…") : tr("Waiting for you to authorize on simkl.com…"))
            ZStack {
                if let code {
                    Text(code.userCode).font(.system(size: 30, weight: .semibold, design: .monospaced)).kerning(3).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .environment(\.layoutDirection, .leftToRight)
                } else if error == nil { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity).frame(height: 72)
            .background(Theme.fillWell, in: .rect(cornerRadius: 12))
            HStack(spacing: 10) {
                if let error {
                    Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                if let code {
                    Button(copied ? tr("Copied") : tr("Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code.userCode, forType: .string)
                        copied = true
                    }
                    .buttonStyle(.setting)
                    Button(tr("Open {site}", ["site": tracker == .trakt ? "trakt.tv" : "simkl.com"])) { if let page = URL(string: code.url) { NSWorkspace.shared.open(page) } }
                        .buttonStyle(.settingMain).keyboardShortcut(.defaultAction)
                }
            }
        }
        .frame(width: 440)
        .task {
            guard let p = model.active else { return }
            do {
                let c = try await model.trackers.deviceCode(tracker)
                withAnimation(Motion.quick) { code = c }
                let why = await model.trackers.await(p.syncId, c)
                guard !Task.isCancelled else { return }
                await model.readConnections()
                if let why { withAnimation(Motion.quick) { error = tr(why); code = nil } } else { close() }
            } catch is CancellationError {
            } catch let e as TrackerRefused {
                error = tr(e.message)
            } catch { self.error = tr("Something went wrong. Try again.") }
        }
    }
}

// MARK: Keys

/// Keys for services Harbor asks on the viewer's behalf, sealed in the profile's vault. A profile
/// that isn't the primary uses the primary's until it types, or picks, its own.
struct KeysPart: View {
    let model: AppModel
    let rows: [KeyRow]

    var body: some View {
        SettingLines { ForEach(rows, id: \.field) { KeyLine(model: model, row: $0) } }
    }
}

private struct KeyLine: View {
    let model: AppModel
    let row: KeyRow

    var body: some View {
        let state = model.center.keys[row.field] ?? KeyState(own: true, value: nil, primaryHas: false)
        let other = model.isMain ? nil : model.primary
        SettingLine(id: row.field, title: tr(row.label), desc: row.desc.isEmpty ? nil : tr(row.desc), press: state.own ? { edit() } : nil,
                    step: other == nil ? nil : { use($0 > 0) }) {
            HStack(spacing: 12) {
                Text(state.value == nil ? tr("Not set") : tr("Saved")).font(.system(size: 13)).foregroundStyle(state.value == nil ? Theme.inkSubtle : Theme.inkMuted)
                if let other {
                    Segments(options: [(false, tr("Use {name}'s", ["name": other.name])), (true, tr("Use my own"))], picked: state.own, pick: use)
                }
                if state.own { Button(state.value == nil ? tr("Add key") : tr("Manage")) { edit() }.buttonStyle(.setting) }
            }
        }
    }

    private func use(_ own: Bool) {
        let model = model, field = row.field
        Task { await model.useOwn(field, own) }
    }

    private func edit() {
        let model = model, row = row, now = model.center.keys[row.field]?.value ?? ""
        model.center.ask { close in KeyDialog(model: model, row: row, now: now, close: close) }
    }
}

private struct KeyDialog: View {
    let model: AppModel
    let row: KeyRow
    let now: String
    let close: () -> Void
    @State private var draft = ""
    @State private var shown = false
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr(row.label), text: row.desc.isEmpty ? nil : tr(row.desc))
            HStack(spacing: 8) {
                SettingField(placeholder: tr(row.placeholder), text: $draft, secure: !shown, width: 372, focus: $focused, submit: { save(draft) })
                SettingIcon(symbol: shown ? "eye.slash" : "eye", label: shown ? tr("Hide") : tr("Reveal")) { shown.toggle(); focused = true }
            }
            HStack(spacing: 10) {
                if !now.isEmpty { Button(tr("common.remove")) { save("") }.buttonStyle(.settingDanger) }
                else if let page = row.page, let url = URL(string: page.address) { Button(tr(page.words)) { NSWorkspace.shared.open(url) }.buttonStyle(.setting) }
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("common.save")) { save(draft) }.buttonStyle(.settingMain).disabled(busy || draft == now)
            }
        }
        .frame(width: 420)
        .task { draft = now; focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private func save(_ value: String) {
        guard !busy else { return }
        busy = true
        Task {
            let saved = await model.saveKey(row.field, value)
            busy = false
            if saved { close() }
        }
    }
}
