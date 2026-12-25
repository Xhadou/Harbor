import HarborKit
import SwiftUI

/// Which videos on YouTube are a title's trailers (src/lib/trailer.ts).
@MainActor
final class TrailerFinder {
    unowned let app: AppModel
    private let tmdb = Tmdb()
    private var ids: [String: [String]] = [:]
    private var gate: (who: String, gate: KidsGate)?

    /// How long the addons may still take once TMDB has answered.
    private let patience: Duration

    init(app: AppModel, patience: Duration = .seconds(1)) { self.app = app; self.patience = patience }

    /// The title's trailers on YouTube, best first (the addon's own before TMDB's with `addonFirst`); none for a kid whose age the title isn't for.
    func candidates(_ ref: TitleRef, meta known: Meta? = nil, addonFirst: Bool = false) async -> [String] { await ask(ref, meta: known, addonFirst: addonFirst) ?? [] }

    /// As `candidates`, and nil where there may be some but nobody could be asked.
    func ask(_ ref: TitleRef, meta known: Meta? = nil, addonFirst: Bool = false) async -> [String]? {
        guard let p = app.active else { return [] }
        let tmdbKey = await app.tmdbKey()
        // Asked anew for a child whose age was changed, and with another TMDB key.
        let who = "\(p.syncId)|\(Viewer(p).kidAge ?? 0)|\(tmdbKey ?? "")", key = "\(who)|\(ref.id)|\(addonFirst)"
        if let hit = ids[key] { return hit }
        if p.kid {
            guard let tmdbKey else { return [] }
            if gate?.who != who { gate = (who, KidsGate(tmdb: TmdbBrowse(key: tmdbKey), viewer: Viewer(p))) }
            do { guard let gate, try await gate.gate.knows(id: ref.id, type: ref.type) else { return [] } } catch BrowseFailure.refused(401) { return [] } catch { return nil }
        }
        let tmdb = tmdb, videos = tmdbKey.map { key in { (m: Meta) in TrailerRules.ids(try await tmdb.videos(key, m)) } }
        let got = await Self.gather(ref, known, addonFirst: addonFirst, patience: patience, videos: videos) { [app] in try await app.meta(ref) }
        if got.keeps { ids[key] = got.ids }
        return got.ids.isEmpty && got.failed ? nil : got.ids
    }

    /// What the addons and TMDB (`videos`, without its key nil) have between them. The addons are asked one after another, and TMDB
    /// beside them: once it has some, a slow addon isn't waited for much longer. `keeps`: another time there would be no more.
    static func gather(_ ref: TitleRef, _ known: Meta?, addonFirst: Bool, patience: Duration, videos: ((Meta) async throws -> [String])?,
                       told: @escaping @MainActor () async throws -> Meta) async -> (ids: [String], keeps: Bool, failed: Bool) {
        let telling = known == nil ? Task { try await told() } : nil
        var meta = known, failed = false, clips: [String] = []
        if let videos { do { clips = try await videos(known ?? Meta(id: ref.id, type: ref.type)) } catch { failed = true } }
        if let telling {
            let late = clips.isEmpty ? nil : Task { if (try? await Task.sleep(for: patience)) != nil { telling.cancel() } }
            defer { late?.cancel() }
            do { meta = try await telling.value } catch is CancellationError {} catch { failed = true }
            // Under a number TMDB doesn't know, which the addon may.
            if clips.isEmpty, let videos, let meta, (meta.imdbId ?? meta.id) != ref.id {
                do { clips = try await videos(meta) } catch { failed = true }
            }
        }
        let own = meta?.trailerStreams.map(\.ytId) ?? []
        let found = !addonFirst && (ref.id.hasPrefix("tmdb:") || known != nil) ? TrailerRules.merge(clips, own) : TrailerRules.merge(own, clips)
        return (found, !found.isEmpty || meta != nil && !failed, failed)
    }
}

extension AppModel {
    /// The profile's own TMDB key, else the primary's.
    func tmdbKey() async -> String? {
        guard let p = active else { return nil }
        if let own = await vault.sealedSetting(p.syncId, "tmdbKey"), !own.isEmpty { return own }
        guard let first = profiles.first(where: \.isPrimary), first.syncId != p.syncId else { return nil }
        return await vault.sealedSetting(first.syncId, "tmdbKey").flatMap { $0.isEmpty ? nil : $0 }
    }
}
