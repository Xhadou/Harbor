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
        /// Whose sign-in was in use, and the account it was for: another list isn't told.
        var owner: String, name: String?
        /// Episode 0: the title is being watched, no more.
        var at: AnimeAt
        var title: String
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

    /// Nil where the list isn't connected.
    private func made(_ profile: String, _ t: Tracker, _ at: AnimeAt, _ title: String) async -> Waiting? {
        guard let s = await trackers.session(profile, t) else { return nil }
        return Waiting(profile: profile, tracker: t.rawValue, owner: await trackers.serving(profile, t), name: s.username, at: at, title: title)
    }

    /// Whether the account it was meant for is still the one that is connected.
    private func stands(_ w: Waiting, _ t: Tracker) async -> Bool {
        guard let s = await trackers.session(w.profile, t) else { return false }
        return await trackers.serving(w.profile, t) == w.owner && (w.name == nil || s.username == nil || s.username == w.name)
    }

    /// Tells the lists what they weren't told. It goes from here once a list took it, or never will. True when nothing of the profile's is left.
    public func sendWaiting(_ profile: String) async -> Bool {
        for w in waiting where w.profile == profile {
            guard let t = Tracker(rawValue: w.tracker), await stands(w, t) else { settle(w); continue }
            guard await !trackers.shut else { continue }
            if w.at.episode > 0 { await tell(w, t, countRewatches: false, tries: [0]) } else if await begin(w, t) { settle(w) }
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
        guard let mine = await made(profile, t, AnimeAt(ids: ids, episode: 0), title), await !begin(mine, t), await trackers.shut else { return }
        keep(mine)
    }

    /// True when there is nothing more to do.
    private func begin(_ w: Waiting, _ t: Tracker) async -> Bool {
        guard let id = w.at.ids.on(t) else { return true }
        let profile = w.profile, key = "\(profile)|\(t.name)|\(id)"
        // Under way it isn't told yet.
        guard marked.insert(key).inserted else { return !busy.contains(key) }
        busy.insert(key)
        defer { busy.remove(key) }
        do {
            let s = try await read(profile, t, id)
            guard ListPlan.marksWatching(s.entry, total: s.total) else { return true }
            if t == .mal { _ = try await trackers.ask(profile, .mal, "PATCH", "/anime/\(id)/my_list_status", form: [("status", "watching")]) }
            else { _ = try await aniList(profile, AniListQueries.saveStatus, ["mediaId": JSON(id), "status": "CURRENT"]) }
            said(t, .watching(title: w.title))
            return true
        } catch {
            marked.remove(key)
            return Self.isFinal(error)
        }
    }

    /// Signed out there, or a title it doesn't have: asking again changes nothing.
    private static func isFinal(_ e: any Error) -> Bool {
        if case .refused(let code)? = e as? BrowseFailure { (400..<500).contains(code) && code != 429 } else { false }
    }

    /// The episode as the entry's progress. What can't be reached is tried again a few times; on a locked phone it waits for that to be opened.
    public func watched(_ profile: String, _ t: Tracker, _ at: AnimeAt, title: String, countRewatches: Bool) async {
        guard at.episode >= 1, let mine = await made(profile, t, at, title) else { return }
        await tell(mine, t, countRewatches: countRewatches, tries: [0, 3_000, 15_000, 60_000])
    }

    private func tell(_ w: Waiting, _ t: Tracker, countRewatches: Bool, tries: [Int]) async {
        guard let id = w.at.ids.on(t) else { return settle(w) }
        let flight = "\(w.profile)|\(t.name)|\(id)|\(w.at.episode)"
        guard busy.insert(flight).inserted else { return }
        defer { busy.remove(flight) }
        var rewatches = countRewatches
        for wait in tries {
            if wait > 0, (try? await sleep(wait)) == nil { return }
            guard await stands(w, t), await !write(w.profile, t, id, w.at, w.title, rewatches) else { return settle(w) }
            // By the time it goes, the show may have been finished elsewhere: that is no rewatch of it. An app asleep waits in here, too.
            if await trackers.shut { keep(w); rewatches = false }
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
        } catch {
            if Self.isFinal(error) { return true }
            if error is BrowseFailure { said(t, .failed(title: title, unreachable: true)) }
            return false
        }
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
