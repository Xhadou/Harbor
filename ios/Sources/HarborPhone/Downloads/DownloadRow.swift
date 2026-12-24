import HarborKit
import SwiftUI

/// One download: its picture, its name, one line on how it stands, and what a press does.
struct DownloadRow: View {
    let item: DownloadItem
    let center: DownloadCenter
    /// While several are picked: whether this one is.
    var picked: Bool?
    var pick: () -> Void = {}
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type

    private var here: Bool { item.status == .done }
    private var edits: Bool { picked != nil }

    var body: some View {
        Group {
            if let picked {
                Button(action: pick) { HStack(spacing: 14) { mark(picked); content } }.buttonStyle(.plain).accessibilityAddTraits(picked ? .isSelected : [])
            } else if here { Button { center.play(item) } label: { content }.buttonStyle(.plain).accessibilityHint(tr("Play")) } else { content }
        }
        .opacity(center.removing.contains(item.id) ? 0.4 : 1)
        .contextMenu { if !edits { deeds } }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 8, leading: Theme.inset, bottom: 8, trailing: Theme.inset)).listRowSeparator(.hidden)
    }

    private var content: some View {
        let lay = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: stuck ? .top : .center, spacing: 14))
        return HStack(spacing: 10) {
            lay {
                picture
                VStack(alignment: .leading, spacing: 3) {
                    Text(DownloadWords.name(item, alone: !here)).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !here, let e = DownloadWords.episode(item) { Text(DownloadWords.joined([e, item.episodeName])).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(type.isAccessibilitySize ? nil : 1) }
                    Text(line).font(.footnote).monospacedDigit().foregroundStyle(item.status == .error ? Theme.danger : Theme.inkMuted).contentTransition(.opacity)
                        .lineLimit(stuck || type.isAccessibilitySize ? nil : 1).minimumScaleFactor(stuck ? 1 : 0.8)
                    if stuck, !edits { again }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if item.active, !edits { ring }
        }
        .contentShape(.rect)
    }

    /// The list's own has its tick in white, and here the disc is white.
    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).symbolRenderingMode(.palette).foregroundStyle(on ? Color.black : Theme.inkMuted, Color.white)
            .contentTransition(.symbolEffect(.replace)).transition(.move(edge: .leading).combined(with: .opacity)).accessibilityHidden(true)
    }

    private var failed: Bool { item.failed }
    private var silent: Bool { center.isSilent(item) }
    /// It needs somebody to do something.
    private var stuck: Bool { failed || silent }
    private var line: String {
        DownloadWords.line(item, speed: center.speeds[item.id] ?? 0, waits: center.waits != nil, silent: silent, resumeMs: here ? app.resumeMs(TitleRef(item), videoId: item.videoId) : nil)
    }

    private var picture: some View {
        // All of one shape, so that the words beside them stand in one line.
        Art(url: item.thumbnail ?? item.background, or: item.poster, side: 104).frame(width: 104, height: 58).clipShape(.rect(cornerRadius: 10))
    }

    /// The same source once more, or another: beside each other where there is room.
    private var again: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 20) { ways }; VStack(alignment: .leading, spacing: 0) { ways } }
            .buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
    }

    @ViewBuilder private var ways: some View {
        if center.can(item).retry { Button { center.retry(item.id) } label: { way(tr("Try again")) } }
        Button(action: choose) { way(tr("Choose another source")) }
    }
    private func way(_ words: String) -> some View { Text(words).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(.rect) }

    /// How far it is, around what a press does.
    private var ring: some View {
        let paused = item.status == .paused
        return Button { paused ? center.resume(item.id) : center.pause(item.id) } label: {
            ZStack {
                Circle().stroke(Color.white.opacity(0.18), lineWidth: 2.5)
                Circle().trim(from: 0, to: item.ratio).stroke(Color.white.opacity(paused ? 0.5 : 1), style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: item.ratio)
                Image(systemName: paused ? "arrow.down" : "pause.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ink).contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 30, height: 30).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paused ? tr("Resume download") : tr("Pause download")).accessibilityValue("\(Int(item.ratio * 100))%")
    }

    @ViewBuilder private var deeds: some View {
        let can = center.can(item)
        if can.play {
            Button(tr("Play"), systemImage: "play") { center.play(item) }
            Button(tr("Play from beginning"), systemImage: "arrow.counterclockwise") { center.play(item, fromStart: true) }
        }
        if can.pause { Button(tr("Pause"), systemImage: "pause") { center.pause(item.id) } }
        if can.resume { Button(tr("Resume"), systemImage: "arrow.down") { center.resume(item.id) } }
        if failed, can.retry { Button(tr("Try again"), systemImage: "arrow.clockwise") { center.retry(item.id) } }
        if stuck { Button(tr("Choose another source"), systemImage: "list.bullet", action: choose) }
        Button(tr("Details"), systemImage: "info.circle") { app.open(TitleRef(item)) }
        Button(tr("Delete"), systemImage: "trash", role: .destructive) { center.run(.delete, on: [item]) }
    }

    private func choose() {
        let video = item.season.flatMap { s in item.episode.map { Video(id: item.videoId, title: item.episodeName, season: s, episode: $0, thumbnail: item.thumbnail) } }
        app.showSources(SourcesRequest(title: TitleRef(item), videoId: item.videoId, episode: video, download: true))
    }
}

extension DownloadItem {
    var failed: Bool { [.error, .interrupted].contains(status) }
}
