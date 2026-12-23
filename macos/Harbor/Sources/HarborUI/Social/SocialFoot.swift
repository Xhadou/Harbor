import HarborKit
import SwiftUI

/// The profile at the sidebar's foot: its panel (account-menu-panel.tsx), and, on the dot, how it can be reached.
struct FootProfile: View {
    let model: AppModel
    let profile: Profile

    var body: some View {
        let desk = model.extras.social
        PanelMenu(pane: { Chrome.shared.pane }) { AccountRows(model: model, profile: profile) } label: {
            HStack(spacing: 8) {
                Avatar(profile: profile, size: 26)
                Text(profile.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .overlay(alignment: .leading) {
            // Beside the picture's button, not in it: one opens the panel, the other the status.
            if desk.hasPage { StatusDot(desk: desk).frame(width: 26, height: 26, alignment: .bottomTrailing).offset(x: 4, y: 4).transition(.opacity) }
        }
        .animation(Motion.quick, value: desk.presence)
    }
}

/// status-control.tsx.
private struct StatusDot: View {
    let desk: SocialDesk
    @State private var over = false

    var body: some View {
        PanelMenu(pane: { Chrome.shared.pane }) {
            Section(tr("Set status")) {
                ForEach(Presence.allCases, id: \.self) { p in
                    MenuRow(end: p == desk.presence ? .tick : .nothing, press: { _ in desk.pick(p) }) {
                        SpokenLabel(title: tr(p.label), shown: HStack(spacing: 12) {
                            Circle().fill(p.color).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr(p.label)).fontWeight(.medium).foregroundStyle(Theme.ink)
                                Text(tr(p.help)).font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                            }
                        })
                    }
                }
            }
        } label: {
            Circle().fill(desk.presence.color).frame(width: 9, height: 9).padding(2).background(Theme.canvas, in: .circle)
                .scaleEffect(over ? 1.15 : 1)
                .padding(3).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .help(tr(desk.presence.label))
        .accessibilityLabel(tr("Set status"))
        .accessibilityValue(tr(desk.presence.label))
    }
}

/// Who this is, who else there is, and what can be done. A child sees only whom to change to, and
/// a profile whose locks are on can be left but not edited.
private struct AccountRows: View {
    let model: AppModel
    let profile: Profile

    var body: some View {
        let others = model.profiles.filter { $0.syncId != profile.syncId }, open = !model.locksHold
        header
        if !others.isEmpty {
            PanelRule()
            PanelHeading { Text(tr("profile.switch")) }
            ForEach(others, id: \.syncId) { p in
                MenuRow(press: { _ in model.leaveProfile(for: p) }) {
                    SpokenLabel(title: p.name, shown: HStack(spacing: 12) {
                        RingedAvatar(profile: p, size: 28).overlay(alignment: .bottomTrailing) { if model.hasPin(p) { lock } }
                        Text(p.name).fontWeight(.medium).foregroundStyle(Theme.ink).lineLimit(1)
                    })
                }
                .accessibilityLabel(p.name)
                .accessibilityHint(model.hasPin(p) ? tr("Enter your PIN") : "")
            }
        }
        if !profile.kid {
            PanelRule()
            if open, model.extras.social.hasPage, let mine = model.extras.social.handle {
                LineButton(tr("View my profile"), .person) { model.openFromSidebar(.profile(mine)) }
            }
            LineButton(tr("profile.whoWatching"), .people) { model.switchProfile() }
            if open {
                LineButton(tr("profile.editThis"), .pencil) { model.openProfileSettings(profile.syncId) }
                if model.allows(.addProfiles) { LineButton(tr("profile.new"), .plus) { model.newProfile() } }
            }
            LineButton(tr("nav.settings"), .gear) { model.openSettings() }
            if open {
                PanelRule()
                LineButton(tr("Sign out of Harbor"), .leave) { model.asksToSignOut() }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RingedAvatar(profile: profile, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(Theme.success).frame(width: 6, height: 6)
                    Text(tr("Signed in to Harbor")).font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 11)
        .frame(minWidth: 245, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var lock: some View {
        Image(systemName: "lock.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(Theme.ink).frame(width: 16, height: 16)
            .background(Theme.canvas, in: .circle).overlay(Circle().strokeBorder(PanelLook.edge, lineWidth: 1)).offset(x: 3, y: 3)
    }
}

/// A profile's picture with a ring of its colour.
private struct RingedAvatar: View {
    let profile: Profile
    let size: CGFloat
    var body: some View { Avatar(profile: profile, size: size).background(Circle().fill(Color(css: profile.color)).padding(-2)) }
}

// MARK: What the panel does

extension AppModel {
    /// Settings, at one profile's own page.
    func openProfileSettings(_ id: String) {
        openSettings(page: "account", tab: "profiles")
        if center.isOpen { center.push(.profile(id)) }
    }

    func newProfile() {
        desk.ask { close in
            NameDialog(title: tr("Add profile"), placeholder: tr("Display name"), action: tr("Create profile"), go: { name in
                if let id = await self.addProfile(name) { self.openProfileSettings(id) }
            }, close: close)
        }
    }

    func asksToSignOut() {
        desk.ask { close in
            ConfirmDialog(title: tr("Sign out"), text: tr("Signed in as {username}", ["username": self.username ?? ""]), action: tr("Sign out"), danger: true, go: { await self.signOut() }, close: close)
        }
    }
}
