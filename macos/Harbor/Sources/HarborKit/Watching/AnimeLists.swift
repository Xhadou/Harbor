import Foundation
import Synchronization

// MyAnimeList and AniList progress, as the Mac's mal/sync.ts and anilist/sync.ts keep it: from
// 90 s in an untouched or planned title goes to Watching, and from 70% the episode is written
// as progress, finishing it at the last episode, or counted as a rewatch on a finished title.
// Anime is matched by its Kitsu id.
//
// What is decided and read from the answers is here; the requests, the tokens and their renewal
// are the caller's (Trackers).

/// The anime playing, as the lists know it: a Kitsu entry and the episode within it.
public struct AnimeTarget: Hashable, Sendable {
    public var kitsu: Int
    public var episode: Int

    public init(kitsu: Int, episode: Int) { self.kitsu = kitsu; self.episode = episode }

    /// From the video's id: `kitsu:42:8` is episode 8, `kitsu:42` (a film) episode 1. Anything else isn't matched.
    public static func of(_ videoId: String) -> AnimeTarget? {
        if !videoId.startsWith("kitsu:") { return nil }
        let parts = videoId.split(on: ":")
        guard parts.count > 1, let kitsu = parts[1].toLong else { return nil }
        let episode: Int
        if parts.count >= 3 {
            guard let e = parts[parts.count - 1].toInt else { return nil }
            episode = e
        } else {
            episode = 1
        }
        return episode >= 1 ? AnimeTarget(kitsu: kitsu, episode: episode) : nil
    }
}

/// A list entry as the service holds it. `completed`: its status is completed; `rewatching`:
/// MyAnimeList's is_rewatching or AniList's REPEATING; `repeatCount`: rewatches counted so far.
public struct ListEntry: Hashable, Sendable {
    public var progress: Int
    public var completed: Bool
    public var rewatching: Bool
    public var planning: Bool
    public var repeatCount: Int
    /// Dropped or on hold, in the service's own word.
    public var shelved: String?

    public init(progress: Int, completed: Bool = false, rewatching: Bool = false, planning: Bool = false, repeatCount: Int = 0, shelved: String? = nil) {
        self.progress = progress; self.completed = completed; self.rewatching = rewatching
        self.planning = planning; self.repeatCount = repeatCount; self.shelved = shelved
    }
}

/// What to write for an episode watched to 70%.
public enum ListWrite: Hashable, Sendable {
    /// A first watch: the episode as progress, completed at the last one.
    case progress(episode: Int, completed: Bool)
    /// A rewatch started or carried on: the episode as rewatch progress.
    case rewatch(episode: Int)
    /// The rewatch's last episode: completed again, with one more rewatch counted.
    case rewatchDone(episode: Int, times: Int)
    /// Past the entry's episodes: AniList looks for the later cour that aired it; MyAnimeList leaves it.
    case beyond
}

public enum ListPlan {
    /// The Mac's syncMalProgress/syncAnimeProgress decision; nil writes nothing. `finishedAt` is
    /// the episode at which this title was last completed here, so the finale's replay doesn't
    /// start a phantom rewatch.
    public static func progress(_ entry: ListEntry?, total: Int, episode: Int, countRewatches: Bool, finishedAt: Int?) -> ListWrite? {
        if episode < 1 { return nil }
        if total > 0 && episode > total { return .beyond }
        if let entry, entry.completed || entry.rewatching {
            // Off: a finished entry stays exactly as the user set it.
            if !countRewatches { return nil }
            if let finishedAt, entry.completed, episode >= finishedAt { return nil }
            if entry.rewatching && total > 0 && episode >= total { return .rewatchDone(episode: total, times: entry.repeatCount + 1) }
            // Starting a rewatch ignores the completed progress; carrying one on only moves forward.
            if entry.rewatching && episode <= entry.progress { return nil }
            return .rewatch(episode: episode)
        }
        if episode <= (entry?.progress ?? 0) { return nil }
        return .progress(episode: episode, completed: total > 0 && episode >= total)
    }

    /// Before 70%: only a title not on the list, or still planned and not yet fully watched, becomes Watching.
    public static func marksWatching(_ entry: ListEntry?, total: Int) -> Bool {
        guard let entry else { return true }
        return entry.planning && !(total > 0 && entry.progress >= total)
    }

    private static let authMessage = try! NSRegularExpression(
        pattern: "^(invalid token|token (?:has )?expired|unauthenticated)\\.?$", options: .caseInsensitive
    )

    /// A request AniList refused for its token (anilist/errors.ts isAuthenticationError).
    public static func anilistAuthError(code: Int, body: String) -> Bool {
        if code == 401 { return true }
        if code != 400 && code != 200 { return false }
        guard let errors = (try? JSON(parsing: body))?.object?["errors"]?.array else { return false }
        return errors.contains { e in
            guard let m = e.object?["message"]?.text?.trimmed else { return false }
            let whole = NSRange(location: 0, length: m.utf16.count)
            return authMessage.firstMatch(in: m, range: whole)?.range == whole
        }
    }

    /// MyAnimeList's and AniList's ids in Kitsu's mappings.
    public static func kitsuMappings(_ o: JSON.Object) -> (mal: Int?, anilist: Int?) {
        guard let data = o["data"]?.array else { return (nil, nil) }
        func id(_ site: String) -> Int? {
            for d in data {
                guard let a = d.object?["attributes"]?.object, a["externalSite"]?.text == site,
                      let n = a["externalId"]?.text?.toLong else { continue }
                return n
            }
            return nil
        }
        return (id("myanimelist/anime"), id("anilist/anime"))
    }

    /// MyAnimeList's and AniList's ids for a Kitsu entry in ARM's answer. Where either is missing
    /// Kitsu's own mappings are looked at too (`completing`), as the Mac asks.
    public static func ids(arm: JSON.Object?) -> (mal: Int?, anilist: Int?) {
        (arm?.int("myanimelist") ?? arm?.int("mal"), arm?.int("anilist"))
    }

    public static func completing(_ ids: (mal: Int?, anilist: Int?), mappings: JSON.Object?) -> (mal: Int?, anilist: Int?) {
        guard let mappings else { return ids }
        let (m, a) = kitsuMappings(mappings)
        return (ids.mal ?? m, ids.anilist ?? a)
    }

    /// The total episodes and the viewer's entry in MyAnimeList's answer for an anime.
    public static func malEntry(_ o: JSON.Object) -> (total: Int, entry: ListEntry?) {
        let total = o.int("num_episodes")?.wrappedToInt32 ?? 0
        let entry = o["my_list_status"]?.object.map { s -> ListEntry in
            let status = s.content("status")
            return ListEntry(
                progress: s.int("num_episodes_watched")?.wrappedToInt32 ?? 0, completed: status == "completed",
                rewatching: s["is_rewatching"]?.looseBool == true, planning: status == "plan_to_watch",
                repeatCount: s.int("num_times_rewatched")?.wrappedToInt32 ?? 0, shelved: ["dropped", "on_hold"].contains(status) ? status : nil
            )
        }
        return (total, entry)
    }

    /// The episodes of a MyAnimeList save's answer, which is what it kept.
    public static func malSavedEpisodes(_ o: JSON.Object) -> Int? { o.int("num_episodes_watched")?.wrappedToInt32 }

    /// The progress an AniList save kept, from the answer's `data`.
    public static func savedProgress(_ data: JSON.Object?) -> Int? {
        data?["SaveMediaListEntry"]?.object?.int("progress")?.wrappedToInt32
    }

    /// An AniList media with the viewer's entry and its first sequel, as `entryQuery` reads it.
    public static func mediaNode(_ o: JSON.Object) -> MediaNode? {
        guard let id = o.int("id") else { return nil }
        let e = o["mediaListEntry"]?.object
        let status = e?.content("status")
        let entry = e.map { e in
            ListEntry(
                progress: e.int("progress")?.wrappedToInt32 ?? 0, completed: status == "COMPLETED", rewatching: status == "REPEATING",
                planning: status == "PLANNING", repeatCount: e.int("repeat")?.wrappedToInt32 ?? 0, shelved: ["DROPPED", "PAUSED"].contains(status) ? status : nil
            )
        }
        var sequel: MediaNode?
        for edge in o["relations"]?.object?["edges"]?.array ?? [] {
            guard let eo = edge.object, eo.content("relationType") == "SEQUEL", let node = eo["node"]?.object.flatMap(mediaNode) else { continue }
            sequel = node
            break
        }
        return MediaNode(id: id, episodes: o.int("episodes")?.wrappedToInt32 ?? 0, finished: o.content("status") == "FINISHED", entry: entry, sequel: sequel)
    }
}

/// An AniList entry with its first sequel, as `entryQuery` reads it.
public final class MediaNode: Sendable, Equatable {
    public let id: Int
    public let episodes: Int
    public let finished: Bool
    public let entry: ListEntry?
    public let sequel: MediaNode?

    public init(id: Int, episodes: Int, finished: Bool, entry: ListEntry?, sequel: MediaNode? = nil) {
        self.id = id; self.episodes = episodes; self.finished = finished; self.entry = entry; self.sequel = sequel
    }

    public func with(finished: Bool? = nil, sequel: MediaNode?? = nil) -> MediaNode {
        MediaNode(id: id, episodes: episodes, finished: finished ?? self.finished, entry: entry, sequel: sequel ?? self.sequel)
    }

    public static func == (a: MediaNode, b: MediaNode) -> Bool {
        a.id == b.id && a.episodes == b.episodes && a.finished == b.finished && a.entry == b.entry && a.sequel == b.sequel
    }
}

/// The later cour that aired an episode, and the episode within it.
public struct SplitEntry: Hashable, Sendable {
    public var mediaId: Int
    public var episode: Int
    public var total: Int
    public var entry: ListEntry?

    public init(mediaId: Int, episode: Int, total: Int, entry: ListEntry?) {
        self.mediaId = mediaId; self.episode = episode; self.total = total; self.entry = entry
    }
}

/// AniList splits a franchise into cours that Kitsu keeps as one entry; numbering runs on across
/// the split, so a finished entry's count is taken off until the sequel holding the episode is
/// found (resolveSplitEntry on the Mac). Only finished entries are passed: an airing one may not
/// have its full count yet.
public func splitEntry(_ media: MediaNode, target: Int, fetch: (Int) async -> MediaNode?) async -> SplitEntry? {
    var seen: Set<Int> = [media.id]
    var current = media
    var remaining = target
    for _ in 0..<4 {
        let total = current.episodes
        if !current.finished || total <= 0 || remaining <= total { return nil }
        remaining -= total
        guard let sequel = current.sequel else { return nil }
        if !seen.insert(sequel.id).inserted { return nil }
        if sequel.episodes > 0 && remaining <= sequel.episodes {
            return SplitEntry(mediaId: sequel.id, episode: remaining, total: sequel.episodes, entry: sequel.entry)
        }
        guard let next = await fetch(sequel.id) else { return nil }
        current = next
    }
    return nil
}

/// One playback's list updates: Watching once from 90 s, the episode once from 70% (the Mac's
/// TASTE_MIN_SEC and SYNC_RATIO) or the watched `point` the profile chose.
public struct AnimeWatch {
    private var sent = 0
    private let share: Double
    private let send: (_ ready: Bool) -> Void

    private static let minMs = 90_000

    public init(point: Double? = nil, send: @escaping (_ ready: Bool) -> Void) {
        share = point ?? cwWatchedRatio
        self.send = send
    }

    public mutating func at(_ pos: Int, _ dur: Int) {
        if pos < Self.minMs { return }
        if dur > 0 && Double(pos) / Double(dur) >= share {
            if sent < 2 { sent = 2; send(true) }
        } else if sent < 1 {
            sent = 1
            send(false)
        }
    }
}

/// MyAnimeList's renewal: its token endpoint, asked directly with the app's public id and no secret,
/// as the body of an `application/x-www-form-urlencoded` request (OkHttp's `FormBody` encoding).
public func malRefreshForm(clientId: String, refresh: String) -> String {
    formEncoded([("client_id", clientId), ("grant_type", "refresh_token"), ("refresh_token", refresh)])
}

/// `name=value` pairs as OkHttp's `FormBody.Builder` writes them: the characters of its form
/// encode set (a space among them, as `%20`), `%`, `+`, controls and everything past ASCII are %XX.
func formEncoded(_ pairs: [(String, String)]) -> String {
    let encodeSet = Set(" \"':;<=>@[]^`{}|/\\?#&!$(),~+%".utf8)
    func encode(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            if b < 0x20 || b >= 0x7F || encodeSet.contains(b) { out += String(format: "%%%02X", b) }
            else { out.unicodeScalars.append(Unicode.Scalar(b)) }
        }
        return out
    }
    return pairs.map { "\(encode($0))=\(encode($1))" }.joined(separator: "&")
}

/// The episode at which each title was last completed, per profile and tracker: so the finale's
/// replay doesn't start a phantom rewatch. A finish counted in this run is remembered always, a
/// film's included (the Mac's rewatchCompleted); across restarts only for multi-episode titles,
/// since a film's replay can't be told from its own last ticks.
public final class FinishedEpisodes: Sendable {
    private let store: any Store
    private let now = Mutex<[String: Int]>([:])

    private static let storeKey = "animeLists.finished.v1"

    public init(_ store: any Store) { self.store = store }

    /// `tracker` is the name the TV's tracker has: "Mal" or "AniList".
    public static func key(profile: String, tracker: String, kitsu: Int) -> String { "\(profile)|\(tracker)|kitsu:\(kitsu)" }

    public func finishedAt(_ key: String) -> Int? { now.withLock { $0[key] } ?? stored().first { $0.key == key }?.value }

    public func remember(_ key: String, episode: Int) {
        now.withLock { $0[key] = episode }
        if episode > 1 {
            var all = stored()
            if let i = all.firstIndex(where: { $0.key == key }) { all[i].value = episode } else { all.append((key, episode)) }
            write(all)
        }
    }

    public func forget(_ key: String) {
        now.withLock { _ = $0.removeValue(forKey: key) }
        let all = stored()
        if all.contains(where: { $0.key == key }) { write(all.filter { $0.key != key }) }
    }

    private func stored() -> [(key: String, value: Int)] {
        guard let raw = store.string(Self.storeKey), let o = (try? JSON(parsing: raw))?.object else { return [] }
        return o.compactMap { k, v in v.looseInt.map { (k, $0.wrappedToInt32) } }
    }

    private func write(_ all: [(key: String, value: Int)]) {
        var o = JSON.Object()
        for (k, v) in all { o[k] = JSON(v) }
        store.set(JSON.object(o).serialized, for: Self.storeKey)
    }
}

/// The GraphQL AniList is asked, as the Mac asks it.
public enum AniListQueries {
    public static let entry = """
        query ($id: Int) {
          Media(id: $id, type: ANIME) {
            id episodes status
            mediaListEntry { id progress status repeat }
            relations { edges { relationType node { id episodes status mediaListEntry { id progress status } } } }
          }
        }
        """

    public static let save = """
        mutation ($mediaId: Int, $progress: Int, $status: MediaListStatus) {
          SaveMediaListEntry(mediaId: $mediaId, progress: $progress, status: $status) { id progress status }
        }
        """

    // AniList counts a finished rewatch by `repeat`, which a status change alone doesn't bump.
    public static let saveRewatchDone = """
        mutation ($mediaId: Int, $progress: Int, $repeat: Int) {
          SaveMediaListEntry(mediaId: $mediaId, progress: $progress, status: COMPLETED, repeat: $repeat) { id progress status repeat }
        }
        """

    public static let saveStatus = """
        mutation ($mediaId: Int, $status: MediaListStatus) {
          SaveMediaListEntry(mediaId: $mediaId, status: $status) { id status }
        }
        """
}
