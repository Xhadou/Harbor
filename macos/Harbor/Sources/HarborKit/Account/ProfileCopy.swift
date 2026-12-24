import Foundation

// What one profile's data brings to another, once (profile-import.ts). Nothing stays linked afterwards.

public enum ProfileCopy {
    public enum Part: String, CaseIterable, Sendable { case settings, addons, watchlist, watched, places }
    public enum How: Sendable { case merge, replace }

    /// The addons a fresh profile starts with ticked.
    public static func usual(_ addons: [JSON.Object]) -> Set<String> {
        Set(addons.compactMap { a in
            guard let url = AddonManager.urlOf(a) else { return nil }
            let name = a["manifest"]?["name"]?.string ?? ""
            return url.lowercased().contains("v3-cinemeta.strem.io") || name.lowercased().contains("cinemeta") ? url : nil
        })
    }

    public static func overlap(_ picked: Set<String>, _ mine: [JSON.Object]) -> Int { Set(mine.compactMap(AddonManager.urlOf)).intersection(picked).count }

    /// The list with the picked ones of `theirs`. Merged, its own come first and stay as they are; only a list
    /// that has some of them already can be replaced.
    public static func addons(_ theirs: [JSON.Object], picked: Set<String>, into mine: [JSON.Object], _ how: How) -> [JSON.Object] {
        let brought = theirs.filter { AddonManager.urlOf($0).map(picked.contains) ?? false }
        if how == .replace, overlap(picked, mine) > 0 { return brought }
        let has = Set(mine.compactMap(AddonManager.urlOf))
        return mine + brought.filter { !has.contains(AddonManager.urlOf($0) ?? "") }
    }

    /// The marks and places a profile keeps in its Stremio library, as its own vault would have them, oldest first.
    /// `episodes`: each show's, which its ticks are counted by; a show without them keeps only its place.
    public static func history(_ library: [LibItem], _ parts: Set<Part>, episodes: [String: [Video]], point: (String) -> Double?) -> [VaultEdit] {
        var out: [VaultEdit] = []
        for i in library {
            guard let s = i.state else { continue }
            let film = i.type == "movie", t = s.lastWatched.map(isoMs).flatMap { $0 > 0 ? $0 : nil } ?? i.mtimeMs
            guard t > 0 else { continue }
            if parts.contains(.watched) {
                if film {
                    if s.flaggedWatched > 0 || s.timesWatched > 0 { out.append(.marks(id: i.id, episodes: [], on: true, t: t)) }
                } else if let videos = episodes[i.id], let keys = WatchedBits.decode(s.watched, videos, strict: true), !keys.isEmpty {
                    out.append(.marks(id: i.id, episodes: videos.filter { keys.contains($0.key) }.map { SeasonEpisode(season: $0.season, episode: $0.episode) }, on: true, t: t))
                }
            }
            if parts.contains(.places), !i.removed || i.temp, s.timeOffset > 0, s.duration > 0 {
                let p = OwnProgress.make(id: i.id, type: i.type, name: i.name, poster: i.poster, videoId: s.videoId ?? i.id,
                                         offsetMs: s.timeOffset, durationMs: s.duration, point: point(i.id), now: t)
                if !p.done, film || p.episode != nil { out.append(contentsOf: VaultEdit.of(p, now: t).prefix(1)) }
            }
        }
        return out.sorted { $0.t < $1.t }
    }

    /// The shows whose ticks can only be read with their episodes at hand.
    public static func ticked(_ library: [LibItem]) -> [LibItem] { library.filter { $0.type != "movie" && $0.state?.watched?.isEmpty == false } }
}

extension Vault {
    /// The lists and the arranged settings of `from` go to `to`. What `to` has of its own stays, the later of the two
    /// winning for one title. `elsewhere`: what `from` keeps in its Stremio library. False when not all of it could be saved.
    public func copy(from: String, to: String, _ parts: Set<ProfileCopy.Part>, elsewhere: [VaultEdit] = []) async throws -> Bool {
        var share = BackupShare(profile: to)
        let sections = [parts.contains(.watched) ? "sealed.watched" : nil, parts.contains(.places) ? "sealed.watching" : nil].compactMap(\.self)
        var docs: [String: JSON] = [:]
        for section in sections {
            var doc = openHeld(from, section)?.object ?? JSON.Object()
            for e in elsewhere where e.section == section { e.apply(to: &doc) }
            docs[section] = .object(doc)
        }
        for kept in BackupMaker.kept where sections.contains(kept.section) {
            let entries = storeItems(docs[kept.section], kept.name).compactMap { key, e -> (key: String, value: JSON)? in
                (kept.set ? e["t"] : e["v"]).map { (key, $0) }
            }
            if !entries.isEmpty { share.lists.append((kept, entries)) }
        }
        if parts.contains(.settings) { for (k, v) in await self.parts(from).arranged { share.arranged[k] = v } }
        return try await restore(share, titles: false, alike: [to])
    }
}
