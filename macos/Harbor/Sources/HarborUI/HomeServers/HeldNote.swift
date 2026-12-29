import HarborKit
import SwiftUI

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

extension HomeServers {
    /// Whether a copy can be reached: one on this Mac always.
    func health(of c: HeldCopy) -> Health {
        switch c {
        case .server(let s): connections.first { $0.id == s.connection.id }.map(state) ?? .inactive
        case .local: .active
        }
    }
}

extension HeldCopy {
    var isLocal: Bool { if case .local = self { true } else { false } }
}
