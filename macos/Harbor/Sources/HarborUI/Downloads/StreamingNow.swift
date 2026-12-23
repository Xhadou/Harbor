import HarborEngine
import HarborKit
import SwiftUI

/// The torrents the engine holds, while there are any (streaming-now.tsx): what a film is being streamed
/// from, or a download fetched out of.
struct StreamingNowButton: View {
    let model: AppModel
    @State private var items: [TorrentEngine.Item] = []

    var body: some View {
        ZStack {
            if !items.isEmpty {
                Button { model.desk.ask { close in StreamingNowDialog(close: close) } } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 13, weight: .medium))
                        Text(tr("Streaming"))
                        Text("\(items.count)").monospacedDigit().foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
                    }
                    .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 34).contentShape(Capsule())
                }
                .buttonStyle(.plain).foregroundStyle(Theme.ink)
                .glassEffect(.regular.interactive(), in: .capsule)
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: items.count)
        .task { await StreamingNow.follow { items = $0 } }
    }
}

@MainActor enum StreamingNow {
    /// Asked every second and a half while somebody looks, and only of an engine that is up.
    static func follow(_ take: ([TorrentEngine.Item]) -> Void) async {
        var last: [TorrentEngine.Item] = []
        while !Task.isCancelled {
            let now = await list()
            if now != last { last = now; take(now) }
            try? await Task.sleep(for: .milliseconds(1500))
        }
    }

    static func list() async -> [TorrentEngine.Item] { Engine.shared.isRunning ? (try? await Engine.shared.torrents.list()) ?? [] : [] }
}

private struct StreamingNowDialog: View {
    let close: () -> Void
    @State private var items: [TorrentEngine.Item] = []
    @State private var asked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                DialogText(title: tr("Streaming now"), text: tr("Sources cached in the background for the streams you are watching"))
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(BarButton(size: 32)).foregroundStyle(Theme.inkMuted).help(tr("Close")).accessibilityLabel(tr("Close"))
            }
            ScrollView {
                VStack(spacing: 4) { ForEach(items) { t in StreamingLine(item: t, run: run).transition(.opacity) } }
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minHeight: 96, maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(idealWidth: 500, maxWidth: 500)
        .animation(Motion.quick, value: items.map(\.id))
        .task { await StreamingNow.follow { items = $0 } }
        // The last one gone: there is nothing left to show.
        .onChange(of: items.isEmpty) { was, empty in if !was, empty { close() } }
    }

    private func run(_ what: @escaping (TorrentEngine) async throws -> Void) {
        Task {
            try? await what(Engine.shared.torrents)
            items = await StreamingNow.list()
        }
    }
}

/// One of them (active-torrent-row.tsx). Taking it off takes everything of it, so that is asked for twice.
private struct StreamingLine: View {
    let item: TorrentEngine.Item
    let run: (@escaping (TorrentEngine) async throws -> Void) -> Void
    @State private var armed = false

    var body: some View {
        let share = item.total > 0 ? min(1, Double(item.downloaded) / Double(item.total)) : 0, done = item.finished || share >= 0.995, hash = item.infoHash
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                GeometryReader { g in
                    Capsule().fill(Theme.fill)
                    Capsule().fill(done ? Theme.success : Theme.accent).frame(width: g.size.width * max(0.02, share)).animation(.easeOut(duration: 0.5), value: share)
                }
                .frame(height: 5)
                Text(words(share, done)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.inkMuted)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 2) {
                if !done {
                    button(item.paused ? "play.fill" : "pause.fill", item.paused ? tr("Resume") : tr("Pause")) { [paused = item.paused] in
                        run { paused ? try await $0.resume(hash) : try await $0.pause(hash) }
                    }
                }
                if armed {
                    Button { armed = false; run { try await $0.remove(hash, deleteFiles: true) } } label: { Label(tr("Delete all"), systemImage: "trash") }
                        .buttonStyle(.settingDanger).help(tr("Deletes every episode cached for this source")).transition(.opacity)
                } else {
                    button("trash", tr("Remove cached source (all episodes)")) { armed = true }.transition(.opacity)
                }
            }
        }
        .padding(.vertical, 8)
        .animation(Motion.quick, value: armed)
        .animation(Motion.quick, value: item.paused)
        .task(id: armed) {
            guard armed, (try? await Task.sleep(for: .milliseconds(3200))) != nil else { return }
            armed = false
        }
    }

    private func words(_ share: Double, _ done: Bool) -> String {
        ["\(Int((share * 100).rounded()))%", item.total > 0 ? "\(DownloadText.size(item.downloaded)) / \(DownloadText.size(item.total))" : "",
         done ? tr("Downloaded") : item.paused ? tr("Paused") : DownloadText.speed(Double(item.downloadSpeed))].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 14, weight: .medium)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(BarButton(size: 34)).foregroundStyle(Theme.inkMuted).help(label).accessibilityLabel(label)
    }
}
