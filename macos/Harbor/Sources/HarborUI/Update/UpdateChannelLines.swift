import AppKit
import HarborKit
import SwiftUI

/// Settings ▸ Advanced ▸ About: early builds, and with them the way back to an earlier version.
struct UpdateChannelLines: View {
    let model: AppModel
    private let updater = Updater.shared
    @State private var open = false

    var body: some View {
        if updater.follows {
            SettingLine(id: "betaUpdates", title: tr("Get beta updates"),
                        desc: updater.settled ? tr("Receive early builds with the newest fixes before they reach the stable release. Betas can be rough around the edges; switch this off to return to stable at the next update.")
                            : tr("Finish the current download or installation before changing channels."),
                        press: flip) { WhiteSwitch(on: updater.beta, flip: flip).disabled(!updater.settled) }
            if updater.beta {
                SettingLine(id: "rollback", title: tr("Roll back to an earlier build"), desc: tr("While beta updates are on, Harbor offers the newest build again on its next check. Turn beta updates off above to stay on an earlier one."), press: unfold) {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).rotationEffect(.degrees(open ? 180 : 0))
                }
                if open { list }
            }
        }
    }

    private func flip() {
        withAnimation(Motion.quick) { updater.take(beta: !updater.beta) }
        model.change("betaUpdates", .bool(updater.beta))
    }

    private func unfold() {
        withAnimation(Motion.open) { open.toggle() }
        if open, updater.versions == nil { Task { await updater.readVersions() } }
    }

    @ViewBuilder private var list: some View {
        if let all = updater.versions {
            let earlier = all.filter { l in UpdateVersion(l.version).flatMap { v in UpdateVersion(updater.version).map { v < $0 } } ?? false }
            let now = all.first { $0.version == updater.version }
            if earlier.isEmpty {
                SettingLine(id: "rollback.none", title: tr("You're on the latest build. Earlier builds show up here as new versions ship.")) { EmptyView() }
            }
            if !earlier.isEmpty {
                line(updater.version, now) { Text(tr("Current")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 16) }
            }
            ForEach(earlier) { l in line(l.version, l) { install(l) } }
            SettingLine(id: "rollback.all", title: tr("Browse all releases"), press: Self.browse) { Image(systemName: "arrow.up.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle) }
                .transition(.opacity)
        } else if updater.versionsFailed {
            SettingLine(id: "rollback.failed", title: tr("Couldn't reach GitHub to load earlier builds. Check your connection and try again.")) {
                Button(tr("Try again")) { Task { await updater.readVersions() } }.buttonStyle(.setting)
                Button(tr("Browse all releases"), action: Self.browse).buttonStyle(.setting)
            }
        } else {
            SettingLine(id: "rollback.wait", title: tr("Loading…")) { ProgressView().controlSize(.small) }
        }
    }

    /// A version with the start of its notes; pressed, all of them.
    private func line(_ version: String, _ l: UpdateListed?, @ViewBuilder _ end: () -> some View) -> some View {
        let about = [l.flatMap(Self.facts), l.map { UpdateRelease.lines($0.notes).prefix(2).joined(separator: " · ") }].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: "\n")
        return SettingLine(id: "rollback.\(version)", title: version, desc: about, press: l.map { l in { read(l) } }, control: end).transition(.opacity)
    }

    private func install(_ l: UpdateListed) -> some View { Button(tr("Install")) { ask(l) }.buttonStyle(.setting).disabled(!updater.settled) }

    private func read(_ l: UpdateListed) {
        model.center.ask { close in
            VersionNotes(listed: l, facts: Self.facts(l), isCurrent: l.version == updater.version, ready: updater.settled, browse: Self.browse, close: close) { ask(l) }
        }
    }

    private static func facts(_ l: UpdateListed) -> String { [l.date.map(day), l.beta ? tr("Beta") : tr("Stable")].compactMap(\.self).joined(separator: " · ") }
    private static func browse() { NSWorkspace.shared.open(UpdateRelease.page) }

    private static func day(_ d: String) -> String { (try? Date(d, strategy: .iso8601.year().month().day())).map { $0.formatted(date: .abbreviated, time: .omitted) } ?? d }

    private func ask(_ l: UpdateListed) {
        model.center.confirm(tr("Go back to {version}?", ["version": l.version]),
                             tr("Harbor downloads that version, checks it and restarts into it. Your library, settings, and downloads all stay put."), tr("Install"), danger: false) { await updater.goBack(to: l) }
    }
}

/// What changed in one version (rollback-row/version-notes-modal.tsx).
private struct VersionNotes: View {
    let listed: UpdateListed
    let facts: String
    let isCurrent: Bool
    let ready: Bool
    let browse: () -> Void
    let close: () -> Void
    let install: () -> Void
    @State private var height: CGFloat = 0

    var body: some View {
        let lines = UpdateRelease.lines(listed.notes)
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: listed.version, text: facts)
            // As high as its words, and scrolled once they are too many.
            ScrollView { words(lines).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 } }
                .scrollBounceBehavior(.basedOnSize).frame(height: min(height, 320))
            HStack(spacing: 10) {
                Button(tr("All releases on GitHub"), action: browse).buttonStyle(.setting)
                Spacer()
                Button(tr("Close"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                if !isCurrent { Button(tr("Install"), action: install).buttonStyle(.settingMain).disabled(!ready) }
            }
        }
        .frame(width: 480)
    }

    private func words(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if lines.isEmpty { Text(tr("No notes were published for this build.")).foregroundStyle(Theme.inkMuted) }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(Theme.inkSubtle).frame(width: 4, height: 4).offset(y: -4)
                    Text(l).foregroundStyle(Theme.ink).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.system(size: 14)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
}
