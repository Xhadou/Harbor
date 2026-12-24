import AppKit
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

/// A film's or episode's download on its page (episode-download-button.tsx): asks for a source, then
/// shows how far it is; a click stops it.
struct DownloadButton: View {
    let model: AppModel
    let title: TitleRef
    let videoId: String
    var video: Video?
    var size: CGFloat = 38
    /// In a list it shows under the pointer, or when it has something to say.
    var shown = true
    @State private var over = false

    var body: some View {
        if model.canDownload {
            let press = DownloadPress(model: model, title: title, videoId: videoId, video: video), item = press.item
            Button(action: press.press) { face(item).frame(width: size, height: size).contentShape(Circle()) }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.ink)
                .background { Circle().fill(over ? Theme.fill : .clear) }
                .onHover { over = $0 }
                .opacity(shown || over || item != nil ? 1 : 0)
                .animation(Motion.quick, value: shown)
                .animation(Motion.quick, value: over)
                .help(label(item)).accessibilityLabel(label(item))
        }
    }

    @ViewBuilder private func face(_ d: DownloadItem?) -> some View {
        switch d?.status {
        case .downloading, .paused:
            ZStack {
                DownloadRing(ratio: d?.ratio ?? 0).padding(3)
                if over { Image(systemName: "xmark").font(.system(size: size * 0.3, weight: .bold)).transition(.opacity) }
                else { Text("\(Int((d?.ratio ?? 0) * 100))").font(.system(size: size * 0.28, weight: .bold).monospacedDigit()).transition(.opacity) }
            }
        case .done: icon("checkmark")
        case .error, .interrupted: icon("arrow.clockwise")
        default: icon("arrow.down.to.line")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: size * 0.38, weight: .semibold)).contentTransition(.symbolEffect(.replace))
    }

    private func label(_ d: DownloadItem?) -> String {
        switch d?.status {
        case .downloading, .paused: tr("Downloading {pct}%, click to cancel", ["pct": Int((d?.ratio ?? 0) * 100)])
        case .done: tr("Saved offline")
        case .error, .interrupted: tr("Download failed, click to retry")
        default: tr("Download for offline")
        }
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

struct DownloadRing: View {
    let ratio: Double
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.03, min(1, ratio))).stroke(.white, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: ratio)
        }
    }
}

/// What a source's button says while the list is there to save from.
struct SourceDownloadLabel: View {
    let model: AppModel
    let request: SourcesRequest
    let source: ScoredStream
    var body: some View {
        let key = DownloadSource(source.parsed.stream).key
        let d = model.extras.downloads.items.first { $0.videoId == request.videoId && $0.source.key == key && $0.status != .canceled }
        switch d?.status {
        case .downloading, .paused: Label("\(Int((d?.ratio ?? 0) * 100))%", systemImage: d?.status == .paused ? "pause.fill" : "arrow.down").monospacedDigit().contentTransition(.numericText())
        case .done: Label(tr("Saved"), systemImage: "checkmark")
        case .error, .interrupted: Label(tr("Retry"), systemImage: "arrow.clockwise")
        default: Label(tr("Download"), systemImage: "arrow.down.to.line")
        }
    }
}

// MARK: The player's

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

struct DownloadControl: View {
    let model: PlayerModel
    var body: some View {
        let d = model.download
        Button { model.downloadPressed() } label: {
            ZStack {
                let posed = model.pose(.download), state = posed ?? (d == nil ? "idle" : d?.active == true ? "downloading" : d?.status == .done ? "complete" : "error")
                let ratio = posed == nil ? d?.ratio ?? 0 : 0.42
                if model.layout.icon(.download, state) != nil { BarIcon(model: model, control: .download, state: state, symbol: "", size: 18) } else if state == "downloading" {
                    DownloadRing(ratio: ratio).frame(width: 30, height: 30)
                    Text("\(Int(ratio * 100))").font(.system(size: 10, weight: .bold).monospacedDigit())
                } else {
                    Image(systemName: state == "complete" ? "checkmark.circle" : state == "idle" ? "arrow.down.to.line" : "exclamationmark.triangle")
                        .font(.system(size: 18, weight: .medium)).contentTransition(.symbolEffect(.replace))
                }
            }
        }
        .buttonStyle(BarButton()).help(model.downloadTip).accessibilityLabel(model.downloadLabel)
    }
}

struct DownloadRow: View {
    let model: PlayerModel
    var body: some View {
        let d = model.download
        PanelRow(icon: d?.status == .done ? "checkmark.circle" : "arrow.down.to.line", title: d?.active == true ? "\(tr("Downloading...")) \(Int((d?.ratio ?? 0) * 100))%" : model.downloadLabel, ticks: false) {
            model.tools.closePanel()
            model.downloadPressed()
        }
    }
}
