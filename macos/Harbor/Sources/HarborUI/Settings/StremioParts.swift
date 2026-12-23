import AppKit
import HarborKit
import SwiftUI

extension AppModel {
    /// A profile on the primary's Stremio login sees that account only when the primary lets it.
    var seesStremio: Bool { Permissions.topicShown(active, center.privileges, .addons) }
}

/// Settings › Account › Stremio: whose login the profile uses, and signing in or out (stremio-card.tsx).
/// Stremio is optional: without a login the profile's library and addons live in its Harbor account.
struct StremioPart: View {
    let model: AppModel
    @State private var shown = false
    @State private var syncing = false

    var body: some View {
        if let p = model.active, !p.kid || model.seesStremio {
            let sharing = p.shareWith.flatMap { id in model.profiles.first { $0.syncId == id } }
            VStack(alignment: .leading, spacing: 20) {
                SettingLines {
                    if let main = model.primary, !p.isPrimary {
                        SettingLine(id: "stremio.whose", title: tr("Stremio account"), desc: sharing.map { tr("Using {name}'s Stremio account.", ["name": $0.name]) },
                                    step: { choose($0 < 0 ? main : nil, p) }) {
                            Segments(options: [(true, tr("Use {name}'s", ["name": main.name])), (false, tr("Use my own"))], picked: sharing != nil) { choose($0 ? main : nil, p) }
                        }
                    }
                    if !model.seesStremio {
                        EmptyView()
                    } else if let user = model.center.stremioUser {
                        let address = user["email"]?.text ?? ""
                        SettingLine(id: "stremio.me", title: tr("Signed in"), desc: address.isEmpty ? nil : shown ? address : Self.masked(address), press: { shown.toggle() }) {
                            if !address.isEmpty { Button(shown ? tr("Hide") : tr("Reveal")) { shown.toggle() }.buttonStyle(.setting) }
                            if sharing == nil { Button(tr("Re-authenticate")) { signInAgain(p) }.buttonStyle(.setting) }
                        }
                        if let id = user["_id"]?.text, !id.isEmpty {
                            SettingLine(id: "stremio.id", title: tr("Stremio ID"), desc: tr("The account identifier Stremio uses for your library and addon collection.")) {
                                Text(id).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Theme.inkMuted).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        collection
                        if sharing == nil, p.isPrimary || p.shareWith == nil {
                            SettingLine(id: "stremio.out", title: tr("Sign out of Stremio"),
                                        desc: tr("Stops syncing on this device. Your library stays safe in your Stremio account."), press: { signOut(p) }) {
                                Button(tr("Sign out")) { signOut(p) }.buttonStyle(.setting)
                            }
                        }
                    } else {
                        SettingLine(id: "stremio.none", title: tr("Not signed in"),
                                    desc: sharing.map { tr("{name} hasn't signed in to Stremio yet.", ["name": $0.name]) }
                                        ?? tr("Sign in to sync your library, watch progress, and addons.")) { EmptyView() }
                    }
                }
                if model.seesStremio, model.center.stremioUser == nil, sharing == nil { StremioSignIn(model: model, profile: p) }
            }
        } else {
            Restricted(model: model, text: tr("Stremio account credentials, install links, and synced addons are restricted to the primary profile."))
        }
    }

    /// The addons the account brings: how many, how fresh, and where they are kept (synced-addons-card.tsx).
    private var collection: some View {
        let read = model.center.shelfRead, count = read == nil ? nil : model.center.shelf?.count
        return SettingLine(id: "stremio.addons", title: tr("Your collection"), desc: read.map { tr("Last synced {n}s ago.", ["n": max(0, Int(-$0.timeIntervalSinceNow.rounded()))]) }
            ?? tr("Pulled from your Stremio account."), press: sync) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(count.map { "\($0)" } ?? "–").font(.system(size: 22, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
                Text(count == 1 ? tr("addon synced") : tr("addons synced")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
            }
            .padding(.trailing, 8)
            Button(syncing ? tr("Syncing…") : tr("Sync now"), action: sync).buttonStyle(.setting).disabled(syncing)
            Button(tr("Manage")) { model.extras.addons.tab = .installed; model.goTo(.addons) }.buttonStyle(.setting)
        }
    }

    private func sync() {
        guard !syncing else { return }
        syncing = true
        Task { await model.readShelf(); syncing = false }
    }

    private func signInAgain(_ p: Profile) {
        let model = model
        model.center.ask { close in StremioSignInDialog(model: model, profile: p, close: close) }
    }

    private func signOut(_ p: Profile) {
        let model = model
        model.center.confirm(tr("Sign out of Stremio"), tr("Stops syncing on this device. Your library stays safe in your Stremio account."), tr("Sign out")) {
            await model.signOutStremio(p)
        }
    }

    private func choose(_ main: Profile?, _ p: Profile) {
        guard (main != nil) != (p.shareWith != nil) else { return }
        let model = model
        guard let main else {
            Task { await model.shareStremio(p, with: nil) }
            return
        }
        let share = { await model.shareStremio(p, with: main) }
        guard model.center.stremioUser != nil else {
            Task { await share() }
            return
        }
        model.center.confirm(tr("Use {name}'s", ["name": main.name]), tr(
            "Switch to sharing? This profile will use {name}'s library, watchlist and addons. Its own data is kept but hidden until you switch back.", ["name": main.name]),
            tr("Switch"), danger: false) { await share() }
    }

    /// "v…t@…": enough to know which account it is.
    static func masked(_ address: String) -> String {
        let parts = address.split(separator: "@", maxSplits: 1)
        guard parts.count == 2, let first = parts[0].first else { return "•••" }
        return "\(first)•••••@\(parts[1])"
    }
}

/// The addons the profile watches from: add, order, configure, remove.
struct AddonsPart: View {
    let model: AppModel
    @State private var link = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        if model.seesStremio {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    SettingField(placeholder: tr("Paste manifest URL or stremio:// link"), text: $link, width: 420, focus: $typing, submit: install)
                    Button(busy ? tr("Installing…") : tr("Install"), action: install).buttonStyle(.settingMain).disabled(busy || link.isEmpty)
                }
                if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).transition(.opacity) }
                if let list = model.center.shelf {
                    if list.isEmpty {
                        Text(tr("No addons installed yet")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).padding(.vertical, 10)
                    } else {
                        SettingLines {
                            ForEach(Array(list.enumerated()), id: \.element) { i, a in
                                AddonLine(model: model, addon: a, first: i == 0, last: i == list.count - 1)
                            }
                        }
                    }
                } else {
                    ProgressView().controlSize(.small).padding(.vertical, 14)
                }
            }
            .animation(Motion.quick, value: error)
            .task(id: model.active.map(model.holder)) { await model.readShelf() }
        }
    }

    private func install() {
        guard !busy, !link.isEmpty else { return }
        busy = true
        error = nil
        Task {
            error = await model.installAddon(link)
            busy = false
            if error == nil { link = "" }
        }
    }
}

private struct AddonLine: View {
    let model: AppModel
    let addon: JSON.Object
    let first: Bool
    let last: Bool
    @State private var opener = MenuOpener()

    var body: some View {
        let url = AddonManager.urlOf(addon) ?? "", name = AddonManager.nameOf(addon)
        let items = menu(url, name)
        SettingLine(id: "addon.\(url)", title: name, desc: about, press: items.isEmpty ? nil : { opener.open(items) }, step: { move($0) }) {
            AddonLogo(addon: addon)
        } control: {
            HStack(spacing: 2) {
                SettingIcon(symbol: "chevron.up", label: tr("Move up")) { move(-1) }.disabled(first)
                SettingIcon(symbol: "chevron.down", label: tr("Move down")) { move(1) }.disabled(last)
                RowMenu(items: items, opener: opener).disabled(items.isEmpty)
            }
        }
    }

    /// "Titles · Sources", and the address without what may be a key in its path.
    private var about: String {
        let words = AddonManager.gives(addon).split(separator: "·").map { $0.trimmingCharacters(in: .whitespaces) }
        _ = [trKey("Titles"), trKey("Sources"), trKey("Subtitles")]
        let host = AddonManager.urlOf(addon).flatMap { URL(string: $0)?.host() } ?? ""
        return (words.map { tr($0) } + [host]).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func move(_ by: Int) {
        guard let url = AddonManager.urlOf(addon) else { return }
        let model = model
        Task { await model.changeAddons { AddonManager.move($0, url: url, by: by) } }
    }

    private func menu(_ url: String, _ name: String) -> [MenuButton.MenuItem] {
        let model = model
        var items: [MenuButton.MenuItem] = []
        if AddonManager.configurable(addon), let page = URL(string: AddonManager.configurePage(url)) {
            items.append(.init(title: tr("Configure")) { NSWorkspace.shared.open(page) })
        }
        if !AddonManager.isProtected(addon) {
            items.append(.init(title: tr("common.remove")) {
                Task { await model.changeAddons { AddonManager.remove($0, url: url) } }
            })
        }
        return items
    }
}

/// An addon's own picture, or a puzzle piece.
private struct AddonLogo: View {
    let addon: JSON.Object

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Theme.elevated)
            Image(systemName: "puzzlepiece.extension").font(.system(size: 15)).foregroundStyle(Theme.inkSubtle)
            if let logo = addon["manifest"]?["logo"]?.text, logo.hasPrefix("http") {
                RemoteImage(logo, width: 38, height: 38).clipShape(.rect(cornerRadius: 9))
            }
        }
        .frame(width: 38, height: 38)
    }
}
