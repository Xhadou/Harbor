import HarborKit
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// Not for children: what is saved here is everyone's.
    var canDownload: Bool { active?.kid != true }

    func download(_ s: ScoredStream, for request: SourcesRequest) {
        extras.downloads.add(request.title, video: request.episode, videoId: request.videoId, source: s.parsed)
    }
}

/// What a press on it does, wherever it stands.
@MainActor struct DownloadPress {
    let model: AppModel
    let title: TitleRef
    let videoId: String
    var video: Video?

    var item: DownloadItem? { model.extras.downloads.item(title: title.id, video: videoId) }

    func press() {
        let center = model.extras.downloads, d = item
        switch d?.status {
        case .downloading, .paused: center.cancel(d!.id)
        case .error, .interrupted: if center.can(d!).retry { center.retry(d!.id) } else { pick() }
        case .done: model.backToPlace(.downloads)
        default: pick()
        }
    }

    private func pick() { model.showSources(SourcesRequest(title: title, videoId: videoId, episode: video, download: true)) }
}
