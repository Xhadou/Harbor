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
            if earlier.isEmpty {
                SettingLine(id: "rollback.none", title: tr("You're on the latest build. Earlier builds show up here as new versions ship.")) { EmptyView() }
            }
            ForEach(earlier) { l in
                SettingLine(id: "rollback.\(l.version)", title: l.version, desc: [l.date.map(Self.day), l.beta ? tr("Beta") : nil].compactMap { $0 }.joined(separator: " · "), press: { ask(l) }) {
                    Button(tr("Install")) { ask(l) }.buttonStyle(.setting).disabled(!updater.settled)
                }
                .transition(.opacity)
            }
        } else if updater.versionsFailed {
            SettingLine(id: "rollback.failed", title: tr("Couldn't reach GitHub to load earlier builds. Check your connection and try again.")) {
                Button(tr("Try again")) { Task { await updater.readVersions() } }.buttonStyle(.setting)
            }
        } else {
            SettingLine(id: "rollback.wait", title: tr("Loading…")) { ProgressView().controlSize(.small) }
        }
    }

    private static func day(_ d: String) -> String { (try? Date(d, strategy: .iso8601.year().month().day())).map { $0.formatted(date: .abbreviated, time: .omitted) } ?? d }

    private func ask(_ l: UpdateListed) {
        model.center.confirm(tr("Go back to {version}?", ["version": l.version]),
                             tr("Harbor downloads that version, checks it and restarts into it. Your library, settings, and downloads all stay put."), tr("Install"), danger: false) { await updater.goBack(to: l) }
    }
}
