import Foundation

// AniList and MyAnimeList kept at the episode that was watched (anilist/sync.ts, mal/sync.ts); what to
// write is decided by ListPlan.

/// How an update stands, as the badge says it (SyncEvent).
public enum ListSync: Hashable, Sendable {
    case syncing(title: String, episode: Int, rewatch: Bool)
    case done(title: String, episode: Int, rewatch: Bool)
    case watching(title: String)
    /// `unreachable`, or an answer that isn't what was asked for.
    case failed(title: String, unreachable: Bool)
}

public actor AnimeListKeeper {
    private let trackers: Trackers
    private let store: Store
    private let finished: FinishedEpisodes
    private let sleep: @Sendable (Int) async throws -> Void
    private let said: @Sendable (Tracker, ListSync) -> Void
    private var busy: Set<String> = []
    private var marked: Set<String> = []

    public init(_ trackers: Trackers, store: Store, sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
                said: @escaping @Sendable (Tracker, ListSync) -> Void) {
        self.trackers = trackers; self.store = store; finished = FinishedEpisodes(store); self.sleep = sleep; self.said = said
    }

    /// What a list wasn't told because the phone was locked and its connection had to be renewed. It waits over a restart, too.
    private struct Waiting: Codable, Hashable {
        var profile, tracker: String
        /// Episode 0: the title is being watched, no more.
        var at: AnimeAt
        var title: String, rewatches: Bool
    }
    private static let waitingKey = "animeLists.waiting.v1", mostWaiting = 50

    private var waiting: [Waiting] {
        get { store.string(Self.waitingKey).flatMap { try? JSONDecoder().decode([Waiting].self, from: Data($0.utf8)) } ?? [] }
        set {
            if newValue.isEmpty { store.remove(Self.waitingKey) } else if let d = try? JSONEncoder().encode(newValue.suffix(Self.mostWaiting)) { store.set(String(decoding: d, as: UTF8.self), for: Self.waitingKey) }
        }
    }

    private func keep(_ w: Waiting) { if !waiting.contains(w) { waiting.append(w) } }
    private func settle(_ w: Waiting) { if waiting.contains(w) { waiting.removeAll { $0 == w } } }

    /// Tells the lists what they weren't told, each once. True when nothing of the profile's is left.
    public func sendWaiting(_ profile: String) async -> Bool {
        for w in waiting where w.profile == profile {
            guard let t = Tracker(rawValue: w.tracker), !(await trackers.shut) else { continue }
            if w.at.episode > 0 { await watched(profile, t, w.at, title: w.title, countRewatches: w.rewatches, tries: [0]) } else { settle(w); await watching(profile, t, w.at.ids, title: w.title) }
        }
        return !waiting.contains { $0.profile == profile }
    }

    private struct State { var total = 0; var entry: ListEntry?; var media: MediaNode? }

    private static func key(_ profile: String, _ t: Tracker, _ ids: AnimeEntryIds) -> String {
        if let k = ids.kitsu { return FinishedEpisodes.key(profile: profile, tracker: t == .mal ? "Mal" : "AniList", kitsu: k) }
        return "\(profile)|\(t == .mal ? "Mal" : "AniList")|\(t.name):\(ids.on(t) ?? 0)"
    }

    private func read(_ profile: String, _ t: Tracker, _ id: Int) async throws -> State {
        if t == .mal {
            guard let o = try await trackers.ask(profile, .mal, "GET", "/anime/\(id)?fields=num_episodes,my_list_status")?.object else { throw BrowseFailure.unreachable }
            let (total, entry) = ListPlan.malEntry(o)
            return State(total: total, entry: entry)
        }
        guard let m = try await node(profile, id) else { throw BrowseFailure.refused(404) }
        return State(total: m.episodes, entry: m.entry, media: m)
    }

    private func node(_ profile: String, _ id: Int) async throws -> MediaNode? { try await Self.node(trackers, profile, id) }

    private static func node(_ trackers: Trackers, _ profile: String, _ id: Int) async throws -> MediaNode? {
        try await aniList(trackers, profile, AniListQueries.entry, ["id": JSON(id)])?["Media"]?.object.flatMap(ListPlan.mediaNode)
    }

    private func aniList(_ profile: String, _ query: String, _ v: JSON.Object) async throws -> JSON.Object? { try await Self.aniList(trackers, profile, query, v) }

    private static func aniList(_ trackers: Trackers, _ profile: String, _ query: String, _ v: JSON.Object) async throws -> JSON.Object? {
        try await trackers.ask(profile, .aniList, "POST", "", json: ["query": .string(query), "variables": .object(v)])?["data"]?.object
    }

    /// A title not on the list, or only planned, is being watched from here on.
    public func watching(_ profile: String, _ t: Tracker, _ ids: AnimeEntryIds, title: String) async {
        guard let id = ids.on(t), await trackers.session(profile, t) != nil, marked.insert("\(profile)|\(t.name)|\(id)").inserted else { return }
        do {
            let s = try await read(profile, t, id)
            guard ListPlan.marksWatching(s.entry, total: s.total) else { return }
            if t == .mal { _ = try await trackers.ask(profile, .mal, "PATCH", "/anime/\(id)/my_list_status", form: [("status", "watching")]) }
            else { _ = try await aniList(profile, AniListQueries.saveStatus, ["mediaId": JSON(id), "status": "CURRENT"]) }
            said(t, .watching(title: title))
        } catch {
            marked.remove("\(profile)|\(t.name)|\(id)")
            if await trackers.shut { keep(.init(profile: profile, tracker: t.rawValue, at: AnimeAt(ids: ids, episode: 0), title: title, rewatches: false)) }
        }
    }

    /// The episode as the entry's progress. What can't be reached is tried again a few times; on a locked phone it waits for that to be opened.
    public func watched(_ profile: String, _ t: Tracker, _ at: AnimeAt, title: String, countRewatches: Bool, tries: [Int] = [0, 3_000, 15_000, 60_000]) async {
        guard let id = at.ids.on(t), at.episode >= 1 else { return }
        let flight = "\(profile)|\(t.name)|\(id)|\(at.episode)"
        guard busy.insert(flight).inserted else { return }
        defer { busy.remove(flight) }
        let mine = Waiting(profile: profile, tracker: t.rawValue, at: at, title: title, rewatches: countRewatches)
        for wait in tries {
            if wait > 0, (try? await sleep(wait)) == nil { return }
            guard await trackers.session(profile, t) != nil, await !write(profile, t, id, at, title, countRewatches) else { return settle(mine) }
            if await trackers.shut { keep(mine) }
        }
    }

    /// True when there is nothing more to do.
    private func write(_ profile: String, _ t: Tracker, _ id: Int, _ at: AnimeAt, _ title: String, _ rewatches: Bool) async -> Bool {
        let key = Self.key(profile, t, at.ids)
        do {
            let s = try await read(profile, t, id)
            guard let what = ListPlan.progress(s.entry, total: s.total, episode: at.episode, countRewatches: rewatches, finishedAt: finished.finishedAt(key)) else { return true }
            switch what {
            case .progress(let e, let done):
                let ok = try await save(profile, t, id, title, e, form: [("num_watched_episodes", String(e)), ("status", done ? "completed" : "watching")], status: done ? "COMPLETED" : "CURRENT")
                // The end of the film goes on reporting: that isn't watching it again.
                if ok, done { finished.remember(key, episode: e) }
                return ok
            case .rewatch(let e):
                finished.forget(key)
                return try await save(profile, t, id, title, e, rewatch: true, form: [("num_watched_episodes", String(e)), ("status", "watching"), ("is_rewatching", "true")], status: "REPEATING")
            case .rewatchDone(let e, let times):
                let ok = try await save(profile, t, id, title, e, rewatch: true, times: times,
                                        form: [("num_watched_episodes", String(e)), ("status", "completed"), ("is_rewatching", "false"), ("num_times_rewatched", String(times))], status: "COMPLETED")
                if ok { finished.remember(key, episode: at.episode) }
                return ok
            case .beyond:
                guard t == .aniList, let m = s.media, let cour = await splitEntry(m, target: at.episode, fetch: { [trackers] in try? await Self.node(trackers, profile, $0) }),
                      cour.entry.map({ !$0.completed && !$0.rewatching && cour.episode > $0.progress }) ?? true else { return true }
                let done = cour.total > 0 && cour.episode >= cour.total
                return try await save(profile, t, cour.mediaId, title, cour.episode, form: [], status: done ? "COMPLETED" : "CURRENT")
            }
        } catch let e as BrowseFailure {
            // Signed out there, or a title it doesn't have: asking again changes nothing.
            if case .refused(let code) = e, (400..<500).contains(code), code != 429 { return true }
            said(t, .failed(title: title, unreachable: true))
            return false
        } catch { return true }
    }

    private func save(_ profile: String, _ t: Tracker, _ id: Int, _ title: String, _ episode: Int, rewatch: Bool = false, times: Int? = nil, form: [(String, String)], status: String) async throws -> Bool {
        said(t, .syncing(title: title, episode: episode, rewatch: rewatch))
        let kept: Int?
        if t == .mal { kept = try await trackers.ask(profile, .mal, "PATCH", "/anime/\(id)/my_list_status", form: form)?.object.flatMap(ListPlan.malSavedEpisodes) }
        else if let times { kept = ListPlan.savedProgress(try await aniList(profile, AniListQueries.saveRewatchDone, ["mediaId": JSON(id), "progress": JSON(episode), "repeat": JSON(times)])) }
        else { kept = ListPlan.savedProgress(try await aniList(profile, AniListQueries.save, ["mediaId": JSON(id), "progress": JSON(episode), "status": .string(status)])) }
        said(t, kept == episode ? .done(title: title, episode: episode, rewatch: rewatch) : .failed(title: title, unreachable: false))
        return kept == episode
    }
}
