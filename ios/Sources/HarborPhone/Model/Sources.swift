import HarborKit
import SwiftUI

/// What is being played: one video of a title, and the sources it can come from.
struct Playing: Identifiable {
    let id = UUID()
    var title: TitleRef
    var meta: Meta?
    var videoId: String
    var episode: Video?
    var startMs: Int?
    /// The source picked by hand; nil: the one it was last played from, else the best.
    var source: ScoredStream?
    /// Says whether another device got further since this began.
    let visit = StremioVisit(began: nowMs())

    var line: String? {
        let at = episode.map { SeasonEpisode(season: $0.season, episode: $0.episode) } ?? (title.isMovie ? nil : seasonEpisode(title.id, videoId))
        guard let at else { return nil }
        let name = episode?.title ?? episode?.name
        return [tr("S{s} E{e}", ["s": at.season, "e": at.episode]), name].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The sources of one video, growing as the addons answer, best first.
@MainActor
@Observable
final class SourceList {
    private(set) var found: [ScoredStream] = []
    private(set) var done = false

    func load(_ model: PhoneModel, title: TitleRef, videoId: String) async {
        let type = title.isMovie ? "movie" : "series", client = model.client
        let languages = (model.settings?["preferredLanguages"]?.array ?? []).compactMap(\.string)
        let serving = model.addons.filter { $0.serves("stream", type: type, id: videoId) }
        var answers: [Int: [AddonStream]] = [:]
        await withTaskGroup(of: (Int, [AddonStream]).self) { group in
            for (i, a) in serving.enumerated() { group.addTask { (i, await client.addonStreams([a], type: type, id: videoId)) } }
            for await (i, list) in group {
                answers[i] = list.filter { $0.sourceKey?.hasPrefix("http") == true }
                let all = answers.sorted { $0.key < $1.key }.flatMap(\.value)
                let ranked = await Task.detached { RankedSources.rank(all, type: type, preferredLanguages: languages, clock: .system) }.value
                if Task.isCancelled { return group.cancelAll() }
                withAnimation(Motion.quick) { found = ranked }
            }
        }
        if !Task.isCancelled { done = true }
    }
}

extension ScoredStream {
    var link: String { parsed.stream.url ?? "" }
    /// "4K · HDR10 · WEB-DL"
    var quality: String {
        var parts = [parsed.resolution.rawValue]
        if let h = parsed.hdrFormat { parts.append(h.rawValue) }
        if parsed.source != .other { parts.append(parsed.source.rawValue) }
        return parts.joined(separator: " · ")
    }
    /// "12.4 GB · Atmos · an addon"
    var facts: String {
        var parts: [String] = []
        if let size = parsed.size, size > 0 { parts.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)) }
        if parsed.audio.codec != .other { parts.append(parsed.audio.codec.rawValue) }
        if !parsed.stream.addonName.isEmpty { parts.append(parsed.stream.addonName) }
        return parts.joined(separator: " · ")
    }
    var file: String { (parsed.stream.behaviorHints?.filename ?? parsed.stream.title ?? parsed.stream.description ?? parsed.stream.name ?? "").components(separatedBy: "\n").first ?? "" }
}

extension PhoneModel {
    /// Of `list`, the one to begin with: where this title was last played from, else the best.
    func pick(_ list: [ScoredStream], for play: Playing) -> ScoredStream? {
        guard let p = active, let last = sourceMemory.get(profile: p.syncId, title: play.title.id) else { return list.first }
        return list.first { $0.link == last.url }
            ?? list.first { last.bingeGroup != nil && $0.parsed.stream.behaviorHints?.bingeGroup == last.bingeGroup && $0.parsed.stream.addonName == last.addon }
            ?? list.first
    }

    func remember(_ s: ScoredStream, for play: Playing) {
        guard let p = active else { return }
        sourceMemory.put(profile: p.syncId, title: play.title.id, source: LastSource(videoId: play.videoId, url: s.link, addon: s.parsed.stream.addonName, bingeGroup: s.parsed.stream.behaviorHints?.bingeGroup))
    }
}
