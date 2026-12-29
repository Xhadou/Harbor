import HarborKit
import SwiftUI

/// Asks the addon that plays for the next episode two minutes before the end, so that it starts sooner
/// (next-episode-prefetch.tsx).
struct NextAskWatch: View {
    let model: PlayerModel

    var body: some View {
        Color.clear.allowsHitTesting(false).task(id: model.request.videoId) {
            while !Task.isCancelled {
                // Looked at again and again: after a pause or a step back the answer may have run out.
                await model.askForNext()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

extension PlayerModel {
    fileprivate func askForNext() async {
        guard let app, app.flag("keepSourceNextEpisode"), app.autoPlayNext, sleep != .episodes(1), !request.isLive, !request.fromPlaylist,
              let from = request.source?.stream.addonId, !from.isEmpty, let dur = state.durationMs, dur > 0, dur - atMs <= 120_000,
              let next = upcoming, next.title.id == request.title.id, let v = next.video,
              app.extras.downloads.saved(title: next.title.id, video: v.id) == nil else { return }
        await app.askNext(SourcesRequest(title: next.title, videoId: v.id, episode: v), from: from)
    }
}

private extension AppModel {
    /// Its answer keeps till the film is over.
    func askNext(_ r: SourcesRequest, from id: String) async {
        guard let addon = addon(like: id), !addon.isPlugin || flag("pluginsBackground") else { return }
        let b = await brief(r)
        guard asked(b).facts?.embedded.isEmpty != false else { return }
        await client.askAhead([addon], b.question, choices: StreamChoices(settings: settings), plugins: addon.isPlugin ? pluginAnswers(r) : nil, ahead, keeps: .seconds(150))
    }
}
