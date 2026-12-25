import HarborKit
import HarborPlayer
import SwiftUI

/// The tracker a title was left part-way at, on its card.
struct TrackerCorner: View {
    let from: String

    private var name: String { from == TrackerPlace.publicMeta ? "PublicMetaDB" : Tracker(rawValue: from)?.label ?? "" }

    var body: some View {
        Text(name).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.6), in: .capsule).padding(8)
            .help(from == Tracker.trakt.rawValue ? tr("Paused on Trakt") : from == Tracker.simkl.rawValue ? tr("Paused on Simkl") : "PublicMetaDB")
    }
}
