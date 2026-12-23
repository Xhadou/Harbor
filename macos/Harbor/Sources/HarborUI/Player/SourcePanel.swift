import HarborKit
import Observation
import SwiftUI

/// The sources of what is playing, asked for once and kept while it plays.
@MainActor
@Observable
final class SourceList {
    private(set) var streams: [ScoredStream]?
    private(set) var busy = false
    @ObservationIgnored private var key = ""
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(app: AppModel) { self.app = app }

    func load(_ r: SourcesRequest, again: Bool = false) {
        let key = "\(r.title.id)|\(r.videoId)"
        guard again || key != self.key else { return }
        if key != self.key { streams = nil }
        self.key = key
        busy = true
        work?.cancel()
        work = Task { [weak self] in
            guard let list = await self?.app?.sources(r), !Task.isCancelled, let self else { return }
            withAnimation(Motion.quick) { self.streams = list; self.busy = false }
        }
    }
}

/// Another source for the film, swapped in where it is (stream-switcher.tsx).
struct SourcePanel: View {
    let model: PlayerModel
    let list: SourceList

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: tr("Switch stream"), count: list.streams?.count) {
                if list.busy { ProgressView().controlSize(.small) } else {
                    IconChip(icon: "arrow.clockwise", label: tr("Refresh sources")) { list.load(model.sourcesRequest, again: true) }
                }
            }
            SourceRows(app: model.app, list: list, playing: model.request.url, host: model.party?.hostSource(for: model.request.title, video: model.request.videoId, roomId: model.request.roomId), notes: model.notes) { s in model.app?.asking(s.parsed) { model.swap(to: s) } }
            PanelNote(text: tr("Click any source to swap in place"))
        }
        .onAppear { list.load(model.sourcesRequest) }
    }
}

/// The list with its filters; also the episode panel's.
struct SourceRows: View {
    /// Whose own badges the rows carry.
    weak var app: AppModel?
    let list: SourceList
    var playing: String?
    /// What the party's host has on.
    var host: RoomSource?
    var notes: (ParsedStream) -> [String] = { _ in [] }
    let pick: (ScoredStream) -> Void
    @State private var quality: String?
    @State private var addon: String?
    @State private var bySize = false
    @State private var shown = 80

    var body: some View {
        if let all = list.streams {
            let rows = arranged(all)
            VStack(spacing: 0) {
                if all.count > 3 { filters(all) }
                if let host { HostSource(source: host, small: true).padding(.horizontal, 12).padding(.bottom, 8) }
                if rows.isEmpty { PanelNote(text: tr("No sources found")) }
                PanelList(most: 380) {
                    ForEach(Array(rows.prefix(shown).enumerated()), id: \.offset) { _, s in row(s) }
                    if rows.count > shown { Chip(title: tr("Load more")) { shown += 80 }.padding(.vertical, 8) }
                }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(tr("Searching sources…")).font(Typeface.small).foregroundStyle(.white.opacity(0.6))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 18)
        }
    }

    private func filters(_ all: [ScoredStream]) -> some View {
        let qualities = Dictionary(grouping: all) { $0.parsed.resolution.rawValue }.mapValues(\.count)
        let addons = Dictionary(grouping: all) { $0.parsed.stream.addonName }.mapValues(\.count)
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                Chip(title: tr("All"), on: quality == nil && addon == nil) { quality = nil; addon = nil }
                ForEach(Resolution.allCases.map(\.rawValue).filter { qualities[$0] != nil }, id: \.self) { q in
                    Chip(title: q, on: quality == q, count: qualities[q]) { quality = quality == q ? nil : q }
                }
                if addons.count > 1 {
                    ForEach(addons.keys.sorted(), id: \.self) { a in Chip(title: a, on: addon == a, count: addons[a]) { addon = addon == a ? nil : a } }
                }
                Chip(title: tr("Largest first"), on: bySize) { bySize.toggle() }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.never)
        .padding(.bottom, 8)
        .animation(Motion.quick, value: quality)
        .animation(Motion.quick, value: addon)
    }

    /// What plays now stands first.
    private func arranged(_ all: [ScoredStream]) -> [ScoredStream] {
        var out = all.filter { (quality == nil || $0.parsed.resolution.rawValue == quality) && (addon == nil || $0.parsed.stream.addonName == addon) }
        if let host { out = host.nearest(out) }
        if bySize { out = out.enumerated().sorted { ($0.element.parsed.size ?? -1, $1.offset) > ($1.element.parsed.size ?? -1, $0.offset) }.map(\.element) }
        if let i = out.firstIndex(where: { $0.parsed.stream.sourceKey == playing }) { out.insert(out.remove(at: i), at: 0) }
        return out
    }

    private func row(_ s: ScoredStream) -> some View {
        let facts = SourceDescription.facts(s.parsed)
        let now = s.parsed.stream.sourceKey == playing
        let name = s.parsed.stream.behaviorHints?.filename ?? s.parsed.stream.title?.split(separator: "\n").first.map(String.init)
        return PanelRow(title: ([facts.quality] + facts.facts).joined(separator: " · "),
                        detail: ([s.parsed.stream.addonName] + notes(s.parsed) + [name ?? ""]).filter { !$0.isEmpty }.joined(separator: " · "), chosen: now) {
            if !now { pick(s) }
        } trailing: {
            HostMatch(match: host?.closeness(s.parsed))
            if !now, let app { FirstOnes(most: 150) { StreamBadgeChips(desk: app.streamBadges, source: s, art: app.flag("showQualityBadge")) }.clipped().padding(.leading, 8) }
            if now { Text(tr("Playing")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7)) }
        }
    }
}
