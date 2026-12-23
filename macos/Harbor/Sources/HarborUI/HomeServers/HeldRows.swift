import HarborKit
import SwiftUI

/// A video's copies at home, over its other sources: on the disk, then on the servers. They keep
/// that order, and `StreamPipeline` never sees them.
struct HeldRows: View {
    let model: AppModel
    let title: TitleRef
    let copies: [HeldCopy]
    /// The place in the page's list the keys are on; these are its first.
    let lit: Int?
    let play: (HeldCopy) -> Void
    @State private var hovered: Int?

    var body: some View {
        let last = model.lastSource(title)?.url
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(copies.enumerated()), id: \.element.id) { i, c in
                if i == 0 || isLocal(copies[i - 1]) != isLocal(c) {
                    Text(isLocal(c) ? tr("On your disk") : tr("Home servers")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted).padding(.top, i == 0 ? 0 : 12)
                }
                let on = i == lit || i == hovered, state = state(c)
                Button { play(c) } label: {
                    HeldLine(copy: c, state: state, lit: on, playedLast: c.id == last)
                        .padding(18)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised.opacity(on ? 1 : 0.7)))
                        .contentShape(Rectangle())
                        .compositingGroup()
                        .lift(on, width: 900)
                }
                .buttonStyle(.plain)
                .disabled(state == .inactive)
                .onHover { hovered = $0 ? i : (hovered == i ? nil : hovered) }
                .contextMenu {
                    Button(tr("Play this version")) { play(c) }
                    if model.active?.kid != true {
                        switch c {
                        case .server: Button(tr("Manage home servers"), action: model.manageServers)
                        case .local(let f): Button(tr("Show in folder")) { model.showInFinder(f) }
                        }
                    }
                }
                .id(i)
            }
        }
        .task { await model.servers.watchHealth() }
    }

    private func state(_ c: HeldCopy) -> HomeServers.Health {
        switch c {
        case .server(let s): model.servers.connections.first { $0.id == s.connection.id }.map(model.servers.state) ?? .inactive
        case .local: .active
        }
    }

    private func isLocal(_ c: HeldCopy) -> Bool { if case .local = c { true } else { false } }
}

/// On a title's page: where it is at home (detail.tsx). Pressed, the copies to pick from.
struct HeldNote: View {
    let model: AppModel
    let title: TitleRef

    private var held: ServerTitle? {
        let ids = model.ids(title)
        guard !ids.isEmpty, !model.servers.titles.isEmpty else { return nil }
        let wanted = ServerIdentity(ids: ids)
        return model.servers.titles.first { $0.kind == (title.isMovie ? .movie : .series) && $0.identity.matches(wanted) }
    }

    private var onDisk: LocalGroup? {
        guard !model.local.library.files.isEmpty else { return nil }
        let ids = model.ids(title)
        guard !ids.isEmpty else { return nil }
        let wanted = ServerIdentity(ids: ids)
        return model.local.groups.first { $0.isShow != title.isMovie && $0.identity.matches(wanted) }
    }

    var body: some View {
        let onDisk = onDisk
        ZStack(alignment: .leading) {
            if held != nil || onDisk != nil {
                HStack(spacing: 8) {
                    if let onDisk {
                        Button { model.openLocal(onDisk) } label: { Label(tr("In your local library"), systemImage: "internaldrive") }.buttonStyle(PillButton())
                    }
                    ForEach(model.servers.enabled.filter { held?.connections.contains($0.id) ?? false }) { c in
                        Button { if let held { model.openAtHome(held, as: title) } } label: {
                            HStack(spacing: 7) {
                                ServerMark(provider: c.provider, size: 18)
                                Text(tr("Available in {name}", ["name": c.name]))
                            }
                            .padding(.leading, -4)
                        }
                        .buttonStyle(PillButton())
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: held?.connections)
        .animation(Motion.quick, value: onDisk?.id)
    }
}
