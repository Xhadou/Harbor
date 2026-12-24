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
