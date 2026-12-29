import HarborKit
import HarborPlayer
import SwiftUI

// MARK: In the player (home-server-quality-control.tsx)

struct HomeQualityMenu: View {
    let model: PlayerModel
    let home: HomePlay

    var body: some View {
        let now = home.playback.quality
        PanelMenu {
            Section(tr("Home server quality")) {
                ForEach(ServerQuality.allCases, id: \.self) { q in
                    Toggle(tr(q.label), isOn: Binding(get: { q == now }, set: { _ in model.switchHome(q) }))
                }
            }
        } label: {
            Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 18, weight: .medium)).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("\(tr("Home server quality")) · \(tr(now.label))")
        .accessibilityLabel("\(tr("Home server quality")): \(tr(now.label))")
    }
}

extension PlayerModel {
    /// The same file in another quality, from where it is; the server keeps to that from now on.
    func switchHome(_ quality: ServerQuality) {
        guard let app, let home = request.home, home.playback.quality != quality else { return }
        let videoId = request.videoId, at = atMs
        Task {
            do {
                let next = try await app.servers.open(home.copy, quality: quality, startMs: at)
                guard request.home == home, request.videoId == videoId else { return }
                app.servers.change(home.copy.connection) { $0.quality = quality }
                var r = request
                r.take(next)
                r.startMs = atMs
                load(r, paused: resting)
            } catch { tools.tell("\((error as? ServerError ?? .unreachable).text) \(tr("Original quality remains available."))") }
        }
    }
}
