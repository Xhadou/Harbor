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
    private var sending = false

    public init(_ trackers: Trackers, store: Store, sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
                said: @escaping @Sendable (Tracker, ListSync) -> Void) {
        self.trackers = trackers; self.store = store; finished = FinishedEpisodes(store); self.sleep = sleep; self.said = said
    }

    /// What a list wasn't told because the phone was locked and its connection had to be renewed, or because its token was
    /// refused. It waits over a restart, too.
    private struct Waiting: Codable, Hashable {
        var profile, tracker: String
        /// Whose sign-in was in use, and the account it was for: another list isn't told.
        var owner: String, name: String?
        /// Episode 0: the title is being watched, no more.
        var at: AnimeAt
        var title: String
        /// The profile counts what is watched again.
        var again: Bool?
    }
    private static let waitingKey = "animeLists.waiting.v1", mostWaiting = 500

    private var waiting: [Waiting] {
        get { store.string(Self.waitingKey).flatMap { try? JSONDecoder().decode([Waiting].self, from: Data($0.utf8)) } ?? [] }
        set {
            if newValue.isEmpty { store.remove(Self.waitingKey) } else if let d = try? JSONEncoder().encode(newValue.suffix(Self.mostWaiting)) { store.set(String(decoding: d, as: UTF8.self), for: Self.waitingKey) }
        }
    }

    private func keep(_ w: Waiting) { if !waiting.contains(w) { waiting.append(w) } }
    private func settle(_ w: Waiting) { if waiting.contains(w) { waiting.removeAll { $0 == w } } }

    /// Nil where the list isn't connected. One whose token was refused is told later.
    private func made(_ profile: String, _ t: Tracker, _ at: AnimeAt, _ title: String, again: Bool? = nil) async -> Waiting? {
        guard let (owner, name) = await trackers.account(profile, t) else { return nil }
        return Waiting(profile: profile, tracker: t.rawValue, owner: owner, name: name, at: at, title: title, again: again)
    }

    private func standing(_ w: Waiting, _ t: Tracker) async -> Trackers.Standing { await trackers.standing(w.profile, t, owner: w.owner, name: w.name) }

    /// Its token was refused: it waits for the next, unless somebody signed out meanwhile.
    private func refused(_ w: Waiting, _ t: Tracker) async { if await standing(w, t) != .gone { keep(w) } }

    public func anyWaiting(_ profile: String) -> Bool { waiting.contains { $0.profile == profile } }

    /// Tells the lists what they weren't told. It goes from here once a list took it, or never will. True when nothing is left
    /// that another try may bring there: what waits for a new sign-in is asked about again when there is one.
    public func sendWaiting(_ profile: String) async -> Bool {
        // Two rounds side by side could write a title's episodes in the wrong order: the later one comes again.
        guard !sending else { return !anyWaiting(profile) }
        sending = true
        defer { sending = false }
        var through = true
        for w in waiting where w.profile == profile {
            guard let t = Tracker(rawValue: w.tracker) else { settle(w); continue }
            switch await standing(w, t) {
            case .gone: settle(w); continue
            case .lost: continue
            case .unsure: through = false; continue
            case .stands: break
            }
            guard await !trackers.shut else { through = false; continue }
            // Told already by another who was at it.
            guard waiting.contains(w) else { continue }
            let told = w.at.episode > 0 ? await tell(w, t, countRewatches: w.again ?? false, tries: [0], late: true) : await begin(w, t)
            switch told {
            case .done: settle(w)
            case .refused: break
            case .failed: through = false
            }
        }
        return through
    }

    private enum Told {
        /// There is nothing more to do.
        case done
        /// The sign-in doesn't hold, and couldn't be renewed.
        case refused
        case failed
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
        guard let mine = await made(profile, t, AnimeAt(ids: ids, episode: 0), title) else { return }
        switch await begin(mine, t) {
        case .done: break
        case .refused: await refused(mine, t)
        case .failed: if await trackers.shut { keep(mine) }
        }
    }

    private func begin(_ w: Waiting, _ t: Tracker) async -> Told {
        guard let id = w.at.ids.on(t) else { return .done }
        let profile = w.profile, key = "\(profile)|\(t.name)|\(id)"
        // Under way it isn't told yet.
        guard marked.insert(key).inserted else { return busy.contains(key) ? .failed : .done }
        busy.insert(key)
        defer { busy.remove(key) }
        do {
            let s = try await read(profile, t, id)
            guard ListPlan.marksWatching(s.entry, total: s.total) else { return .done }
            if t == .mal { _ = try await trackers.ask(profile, .mal, "PATCH", "/anime/\(id)/my_list_status", form: [("status", "watching")]) }
            else { _ = try await aniList(profile, AniListQueries.saveStatus, ["mediaId": JSON(id), "status": "CURRENT"]) }
            said(t, .watching(title: w.title))
            return .done
        } catch {
            marked.remove(key)
            return Self.outcome(error)
        }
    }

    /// A title it doesn't have: asking again changes nothing. A token that isn't taken says nothing of the episode.
    private static func outcome(_ e: any Error) -> Told {
        guard case .refused(let code)? = e as? BrowseFailure else { return .failed }
        return code == 401 ? .refused : (400..<500).contains(code) && code != 429 ? .done : .failed
    }

    /// The episode as the entry's progress. What can't be reached is tried again a few times; on a locked phone it waits for that to be opened.
    public func watched(_ profile: String, _ t: Tracker, _ at: AnimeAt, title: String, countRewatches: Bool) async {
        guard at.episode >= 1, let mine = await made(profile, t, at, title, again: countRewatches) else { return }
        switch await tell(mine, t, countRewatches: countRewatches, tries: [0, 3_000, 15_000, 60_000]) {
        case .done: settle(mine)
        case .refused: await refused(mine, t)
        case .failed: break
        }
    }

    private func tell(_ w: Waiting, _ t: Tracker, countRewatches: Bool, tries: [Int], late: Bool = false) async -> Told {
        guard let id = w.at.ids.on(t) else { return .done }
        let flight = "\(w.profile)|\(t.name)|\(id)|\(w.at.episode)"
        guard busy.insert(flight).inserted else { return .failed }
        defer { busy.remove(flight) }
        var late = late
        for wait in tries {
            if wait > 0, (try? await sleep(wait)) == nil { return .failed }
            switch await standing(w, t) {
            case .gone: return .done
            case .lost: return .refused
            case .unsure: continue
            case .stands: break
            }
            let told = await write(w.profile, t, id, w.at, w.title, rewatches: countRewatches, late: late)
            if told != .failed { return told }
            // By the time it goes, the show may have been finished elsewhere: that is no rewatch of it. An app asleep waits in here, too.
            if await trackers.shut { keep(w); late = true }
        }
        return .failed
    }

    private func write(_ profile: String, _ t: Tracker, _ id: Int, _ at: AnimeAt, _ title: String, rewatches: Bool, late: Bool) async -> Told {
        let key = Self.key(profile, t, at.ids)
        do {
            let s = try await read(profile, t, id)
            // One that comes late carries a rewatch on, and never begins one.
            let counts = rewatches && (!late || s.entry?.rewatching == true)
            guard let what = ListPlan.progress(s.entry, total: s.total, episode: at.episode, countRewatches: counts, finishedAt: finished.finishedAt(key)) else { return .done }
            switch what {
            case .progress(let e, let done):
                // Given up or put aside since then: that stands, with the episode.
                let shelved = late ? s.entry?.shelved : nil
                let ok = try await save(profile, t, id, title, e, form: [("num_watched_episodes", String(e)), ("status", shelved ?? (done ? "completed" : "watching"))], status: shelved ?? (done ? "COMPLETED" : "CURRENT"))
                // The end of the film goes on reporting: that isn't watching it again.
                if ok, done { finished.remember(key, episode: e) }
                return ok ? .done : .failed
            case .rewatch(let e):
                finished.forget(key)
                return try await save(profile, t, id, title, e, rewatch: true, form: [("num_watched_episodes", String(e)), ("status", "watching"), ("is_rewatching", "true")], status: "REPEATING") ? .done : .failed
            case .rewatchDone(let e, let times):
                let ok = try await save(profile, t, id, title, e, rewatch: true, times: times,
                                        form: [("num_watched_episodes", String(e)), ("status", "completed"), ("is_rewatching", "false"), ("num_times_rewatched", String(times))], status: "COMPLETED")
                if ok { finished.remember(key, episode: at.episode) }
                return ok ? .done : .failed
            case .beyond:
                guard t == .aniList, let m = s.media, let cour = await splitEntry(m, target: at.episode, fetch: { [trackers] in try? await Self.node(trackers, profile, $0) }),
                      cour.entry.map({ !$0.completed && !$0.rewatching && cour.episode > $0.progress }) ?? true else { return .done }
                let done = cour.total > 0 && cour.episode >= cour.total
                return try await save(profile, t, cour.mediaId, title, cour.episode, form: [], status: done ? "COMPLETED" : "CURRENT") ? .done : .failed
            }
        } catch {
            let told = Self.outcome(error)
            if told == .failed, error is BrowseFailure { said(t, .failed(title: title, unreachable: true)) }
            return told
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
