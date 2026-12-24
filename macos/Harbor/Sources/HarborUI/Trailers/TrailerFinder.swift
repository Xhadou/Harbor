import HarborKit
import SwiftUI

/// Which videos on YouTube are a title's trailers (src/lib/trailer.ts).
@MainActor
final class TrailerFinder {
    unowned let app: AppModel
    private let tmdb = Tmdb()
    private var ids: [String: [String]] = [:]
    private var gate: (profile: String, gate: KidsGate)?

    init(app: AppModel) { self.app = app }

    /// The title's trailers on YouTube, best first (the addon's own before TMDB's with `addonFirst`); none for a kid whose age the title isn't for.
    func candidates(_ ref: TitleRef, meta known: Meta? = nil, addonFirst: Bool = false) async -> [String] {
        guard let p = app.active else { return [] }
        let key = "\(p.syncId)|\(ref.id)|\(addonFirst)"
        if let hit = ids[key] { return hit }
        let tmdbKey = await app.tmdbKey()
        if p.kid {
            guard let tmdbKey else { return [] }
            if gate?.profile != p.syncId { gate = (p.syncId, KidsGate(tmdb: TmdbBrowse(key: tmdbKey), viewer: Viewer(p))) }
            guard let gate, await gate.gate.allows(id: ref.id, type: ref.type) else { return [] }
        }
        var meta = known
        if meta == nil { meta = try? await app.meta(ref) }
        let own = meta?.trailerStreams.map(\.ytId) ?? []
        var clips: [String] = []
        if let tmdbKey { clips = TrailerRules.ids(await tmdb.videos(tmdbKey, meta ?? Meta(id: ref.id, type: ref.type))) }
        let found = !addonFirst && (ref.id.hasPrefix("tmdb:") || known != nil) ? TrailerRules.merge(clips, own) : TrailerRules.merge(own, clips)
        if meta != nil || !found.isEmpty { ids[key] = found }
        return found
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
