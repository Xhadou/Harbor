import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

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
