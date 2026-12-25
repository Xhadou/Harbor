import HarborKit
import SwiftUI

/// Which videos on YouTube are a title's trailers (src/lib/trailer.ts).
@MainActor
final class TrailerFinder {
    unowned let app: AppModel
    private let tmdb = Tmdb()
    private var ids: [String: [String]] = [:]
    private var gate: (who: String, gate: KidsGate)?

    init(app: AppModel) { self.app = app }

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
        var meta = known, failed = false
        if meta == nil { do { meta = try await app.meta(ref) } catch is CancellationError {} catch { failed = true } }
        let own = meta?.trailerStreams.map(\.ytId) ?? []
        var clips: [String] = []
        if let tmdbKey { do { clips = TrailerRules.ids(try await tmdb.videos(tmdbKey, meta ?? Meta(id: ref.id, type: ref.type))) } catch { failed = true } }
        let found = !addonFirst && (ref.id.hasPrefix("tmdb:") || known != nil) ? TrailerRules.merge(clips, own) : TrailerRules.merge(own, clips)
        if !found.isEmpty || meta != nil && !failed { ids[key] = found }
        return found.isEmpty && failed ? nil : found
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
