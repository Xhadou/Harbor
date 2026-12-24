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

extension PlayerModel {
    var canDownload: Bool { !kid && !request.isLive && !request.fromPlaylist && (request.source.map { $0.stream.url != nil || $0.stream.infoHash != nil } ?? false) }

    var download: DownloadItem? {
        guard let source = request.source else { return nil }
        let key = DownloadSource(source.stream).key
        return app?.extras.downloads.items.first { $0.videoId == request.videoId && $0.source.key == key && $0.status != .canceled }
    }

    /// The film as it plays, under a name and in a place the viewer picks.
    func saveVideo() {
        guard let app, let source = request.source, let window = Self.window else { return }
        let from = DownloadSource(source.stream), n = request.numbers, ext = DownloadName.ext(of: from)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = DownloadName.file(title: request.title.name, releaseInfo: request.title.releaseInfo, season: n?.season, episode: n?.episode, label: request.sourceLabel, ext: ext)
        panel.allowedContentTypes = [UTType(filenameExtension: ext)].compactMap(\.self)
        panel.directoryURL = app.extras.downloads.folder
        let request = request
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                app.extras.downloads.add(request.title, video: request.episode, videoId: request.videoId, source: source, to: url)
                self?.tools.tell(tr("Downloading..."), for: 2.5)
            }
        }
    }

    func downloadPressed() {
        guard let center = app?.extras.downloads else { return }
        switch download?.status {
        case .downloading, .paused: center.cancel(download!.id)
        case .done: center.reveal(download!)
        case .error, .interrupted: center.can(download!).retry ? center.retry(download!.id) : saveVideo()
        default: saveVideo()
        }
    }

    var downloadLabel: String {
        switch download?.status {
        case .downloading, .paused: tr("Downloading {pct}%, click to cancel", ["pct": Int((download?.ratio ?? 0) * 100)])
        case .done: tr("Show downloaded file")
        case .error, .interrupted: tr("Download failed, click to retry")
        default: tr("Download video")
        }
    }

    /// Under the pointer it says more (download-button.tsx).
    var downloadTip: String {
        guard let d = download else { return tr("Download") }
        return switch d.status {
        case .downloading, .paused: DownloadText.tip(d, speed: app?.extras.downloads.speeds[d.id] ?? 0)
        case .done: tr("Saved to {folder} · open folder", ["folder": d.file.deletingLastPathComponent().lastPathComponent])
        case .error: tr("Failed: {message}", ["message": d.error ?? tr("download error")])
        default: downloadLabel
        }
    }
}
