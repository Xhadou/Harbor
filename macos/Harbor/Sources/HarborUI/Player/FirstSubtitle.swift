import HarborKit
import SwiftUI

/// What the viewer settled before the film began.
enum FirstSubtitle: Hashable { case none, online(OnlineSubtitle) }

extension AppModel {
    /// Whether subtitles are asked for between the source and the film: only for one picked by hand.
    func asksSubtitles(_ r: PlaybackRequest) -> Bool {
        playerExtras.asksSubtitles && !r.auto && !r.isLive && !r.fromPlaylist && extras.party.joined == false && active?.kid != true && playback == nil
    }

    func chooseSubtitles(for r: PlaybackRequest) {
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { choosingSubtitles = r }
    }

    /// `pick`: nil lets the player choose as it always does.
    func start(_ r: PlaybackRequest, with pick: FirstSubtitle?) {
        var next = r
        next.firstSubtitle = pick
        start(next)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { choosingSubtitles = nil }
    }

    func dropSubtitleStep() { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { choosingSubtitles = nil } }
}
