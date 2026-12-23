import AppKit
import HarborKit
import SwiftUI

/// PublicMetaDB among the trackers: whose key the profile uses, and connecting its own (publicmetadb-panel.tsx).
struct PublicMetaLine: View {
    let model: AppModel

    var body: some View {
        let state = model.extras.sites.publicMetaState, other = model.isMain ? nil : model.primary
        SettingLine(id: "tracker.publicmetadb", title: "PublicMetaDB", desc: text(state), press: state.own && !state.connected ? { act(state) } : nil, step: other == nil ? nil : { use($0 > 0) }) {
            TrackerLogo(file: "services/publicmetadb.svg", size: 28).frame(width: 56, height: 56).background(Theme.elevated, in: .circle)
        } control: {
            HStack(spacing: 10) {
                if let other { Segments(options: [(false, tr("Use {name}'s", ["name": other.name])), (true, tr("Use my own"))], picked: state.own, pick: use) }
                if state.connected, let name = state.name, let n = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let page = URL(string: "\(PublicMetaDb.site)/u/\(n)") {
                    Button(tr("Open profile")) { NSWorkspace.shared.open(page) }.buttonStyle(.setting)
                }
                if state.own, state.connected { Button(tr("Disconnect")) { act(state) }.buttonStyle(.setting) }
                else if state.own { Button(tr("Connect {service}", ["service": "PublicMetaDB"])) { act(state) }.buttonStyle(.settingMain) }
            }
        }
    }

    private func text(_ s: Connection) -> String {
        if s.connected { return [tr("Connected"), s.name].compactMap { $0 }.joined(separator: " · ") }
        return s.own ? tr("Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect.") : tr("Not connected")
    }

    private func use(_ own: Bool) {
        let model = model
        Task { await model.useOwn(PublicMetaDb.key, own) }
    }

    private func act(_ s: Connection) {
        let model = model
        if s.connected {
            model.center.confirm(tr("Disconnect PublicMetaDB?"), tr("Playback scrobbling and resume point sync with PublicMetaDB will stop for this profile."), tr("Disconnect")) {
                guard let p = model.active else { return }
                await model.extras.sites.publicMeta.disconnect(p.syncId)
                await model.readConnections()
            }
        } else { model.center.ask { close in PublicMetaDialog(model: model, close: close) } }
    }
}

/// What it is told, the name on its site, and whether the key still works.
struct PublicMetaLines: View {
    let model: AppModel
    @State private var checking = false

    var body: some View {
        let state = model.extras.sites.publicMetaState
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: "PublicMetaDB", subtitle: tr("Harbor will scrobble your playback progress and sync watch history with PublicMetaDB."))
            SettingLines {
                CatalogRow(model: model, row: SettingsRow(id: "publicmetadbScrobbleEnabled", label: trKey("Scrobble playback progress"),
                                                          desc: trKey("Automatically save resume points and mark completed items in PublicMetaDB as you watch."), get: { .bool($0.setting("publicmetadbScrobbleEnabled")?.bool != false) }))
                if state.own {
                    SettingLine(id: "publicmetadb.name", title: tr("PublicMetaDB username"), desc: state.name.map { tr("Profile linked to publicmetadb.com/u/{username}", ["username": $0]) } ?? tr("Set your username to link directly to your public profile."), press: rename) {
                        Button(state.name == nil ? tr("Set username") : tr("Change"), action: rename).buttonStyle(.setting)
                    }
                }
                SettingLine(id: "publicmetadb.check", title: tr("Verify connection"), desc: tr("Test that your stored API key is still valid and reachable."), press: check) {
                    Button(checking ? tr("Verifying...") : tr("Test Connection"), action: check).buttonStyle(.setting).disabled(checking)
                }
            }
        }
    }

    private func rename() {
        let model = model, now = model.extras.sites.publicMetaState.name ?? ""
        model.center.ask { close in
            NameDialog(title: tr("PublicMetaDB username"), placeholder: tr("e.g. username"), text: now, action: tr("common.save"), go: { name in
                guard let p = model.active else { return }
                await model.extras.sites.publicMeta.rename(p.syncId, name)
                await model.readConnections()
            }, close: close, blankAllowed: true)
        }
    }

    private func check() {
        guard !checking, let p = model.active else { return }
        checking = true
        Task {
            let good = await model.extras.sites.publicMeta.verify(p.syncId)
            checking = false
            model.center.say(good ? tr("Connection verified") : tr("Connection failed"), bad: !good)
        }
    }
}

private struct PublicMetaDialog: View {
    let model: AppModel
    let close: () -> Void
    @State private var name = ""
    @State private var key = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var naming: Bool
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Connect {service}", ["service": "PublicMetaDB"]), text: tr("Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect."))
            field(tr("Username (optional)")) { SettingField(placeholder: tr("e.g. username"), text: $name, width: 440, focus: $naming, submit: { typing = true }) }
            field(tr("API Key")) { SettingField(placeholder: "pm-...", text: $key, secure: true, width: 440, focus: $typing, submit: send) }
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            HStack(spacing: 10) {
                Button(tr("Get an API key")) { NSWorkspace.shared.open(URL(string: PublicMetaDb.site)!) }.buttonStyle(.setting)
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Verifying...") : tr("Connect"), action: send).buttonStyle(.settingMain).disabled(busy)
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: error)
        .task { naming = true; try? await Task.sleep(for: .milliseconds(120)); naming = true }
    }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) { Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted); content() }
    }

    private func send() {
        guard !busy, let p = model.active else { return }
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { error = tr("Please enter your PublicMetaDB API key"); return }
        busy = true
        error = nil
        Task {
            let good = await model.extras.sites.publicMeta.connect(p.syncId, key: key, username: name)
            if good { await model.readConnections() }
            busy = false
            if good { close() } else { error = tr("Invalid API key or unable to reach PublicMetaDB") }
        }
    }
}
