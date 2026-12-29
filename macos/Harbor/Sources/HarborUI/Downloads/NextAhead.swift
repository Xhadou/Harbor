import HarborKit
import Observation
import SwiftUI

/// Keeps the next episode coming while the player is up, whether its panel is open or not.
struct NextAheadWatch: View {
    let model: PlayerModel

    private struct Seen: Equatable { var video: String, up: Bool, status: DownloadItem.Status? }

    var body: some View {
        if let desk = model.app?.extras.ahead {
            Color.clear.allowsHitTesting(false)
                .onChange(of: Seen(video: model.request.videoId, up: model.opened != nil, status: desk.item(model)?.status), initial: true) { desk.look(model) }
                .onDisappear { desk.stop() }
        }
    }
}

/// Over the episodes in the player: the switch, and how the next one stands.
struct NextAheadRow: View {
    let model: PlayerModel

    var body: some View {
        if model.canPrepareNext, let desk = model.app?.extras.ahead, let next = desk.video {
            let words = desk.words(model)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Auto pre-download next episode")).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    Text("\(NextAheadDesk.name(next)) · \(words.line)").font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    if let below = words.below { Text(below).font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).lineLimit(2).transition(.opacity) }
                }
                Spacer(minLength: 0)
                if desk.on {
                    IconChip(icon: desk.tells ? "bell" : "bell.slash", label: desk.tells ? tr("Turn off pre-download notifications") : tr("Turn on pre-download notifications")) { desk.toggleTelling() }.transition(.opacity)
                }
                WhiteSwitch(on: desk.on) { desk.toggle(model) }.accessibilityLabel(tr("Auto pre-download next episode"))
            }
            .padding(.horizontal, 16).padding(.bottom, 14)
            .animation(Motion.quick, value: words.below)
        }
    }
}
