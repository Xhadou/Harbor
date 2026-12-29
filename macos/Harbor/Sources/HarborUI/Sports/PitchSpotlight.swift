import AppKit
import HarborKit
import SwiftUI

/// The game on the pitch and how both sides line up, once a line-up is out (hub-pitch-spotlight.tsx).
struct PitchSpotlight: View {
    let sports: SportsModel
    let game: SportsGame
    let width: CGFloat
    @State private var detail: MatchDetail?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let d = detail {
                let score = d.game.state == .pre ? tr("vs") : "\(d.game.home.score) – \(d.game.away.score)"
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "\(game.home.name)  \(score)  \(game.away.name)").font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
                        Text(tr("The shape of the game. Explore the announced lineup.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    }
                    Spacer(minLength: 12)
                    Button(tr("Match center")) { sports.open(game) }.buttonStyle(PillButton(large: true))
                }
                SoccerLineups(detail: d, width: width, benches: false)
            }
        }
        .padding(.horizontal, Theme.pageInset)
        // Nothing out yet takes no room between the rows.
        .padding(.bottom, detail == nil ? -36 : 0)
        .transition(.opacity)
        .task {
            while !Task.isCancelled {
                if NSApp.occlusionState.contains(.visible), let d = await sports.feed.detail(game), !d.homeRoster.isEmpty || !d.awayRoster.isEmpty {
                    withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { detail = d }
                }
                guard (try? await Task.sleep(for: .seconds(game.state == .live ? 60 : 600))) != nil else { return }
            }
        }
    }
}
