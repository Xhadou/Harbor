import Foundation

/// A change to what a profile watches, on its way into its vault. It is kept until it is there, and says when
/// it was made: sent late, it leaves alone whatever another device has changed since.
public enum VaultEdit: Hashable, Sendable {
    /// One playback's place (`editWatching`).
    case place(cw: JSON.Object, key: String, resume: JSON.Object, finishedMovie: Bool, over: Bool, t: Int)
    /// A film (`episodes` empty) or some episodes, watched or not.
    case marks(id: String, episodes: [SeasonEpisode], on: Bool, t: Int)
    /// The place in a film, or in an episode.
    case forgotten(ids: [String], at: SeasonEpisode?, t: Int)
    case dismissed(ids: [String], videoId: String?, t: Int)
    case dropped(ids: [String], t: Int)
    /// Out of the history: a title's every place goes, and what is watched of it from here on counts again.
    case cleared(ids: [String], t: Int)

    public var section: String { if case .marks = self { "sealed.watched" } else { "sealed.watching" } }

    public var t: Int {
        switch self {
        case .place(_, _, _, _, _, let t), .marks(_, _, _, let t), .forgotten(_, _, let t), .dismissed(_, _, let t), .dropped(_, let t), .cleared(_, let t): t
        }
    }

    /// Everything one playback writes: its place, and its mark once it was seen far enough.
    public static func of(_ p: OwnProgress, now: Int) -> [VaultEdit] {
        guard let id = p.cw["id"]?.text else { return [] }
        var out = [VaultEdit.place(cw: p.cw, key: p.resumeKey, resume: p.resume, finishedMovie: p.finishedMovie, over: p.over, t: now)]
        if p.watched { out.append(.marks(id: id, episodes: p.season.flatMap { s in p.episode.map { [SeasonEpisode(season: s, episode: $0)] } } ?? [], on: true, t: now)) }
        return out
    }

    public func apply(to doc: inout JSON.Object) {
        switch self {
        case .place(let cw, let key, let resume, let finished, let over, let t):
            guard let id = cw["id"]?.text else { return }
            editWatching(&doc, id: id, cw: cw, resumeKey: key, resume: resume, finishedMovie: finished, over: over, t: t)
        case .marks(let id, let episodes, let on, let t):
            for at in episodes.isEmpty ? [nil] : episodes.map(Optional.some) {
                if let had = markTime(doc, id: id, at: at), had > t { continue }
                if on { editWatched(&doc, id: id, season: at?.season, episode: at?.episode, t: t) } else { editUnwatched(&doc, id: id, season: at?.season, episode: at?.episode, t: t) }
            }
        case .forgotten(let ids, let at, let t): editForgotten(&doc, ids: ids, at: at, t: t)
        case .dismissed(let ids, let video, let t): editDismissed(&doc, ids: ids.filter { keyedTime(doc["dismissed"], $0) ?? 0 <= t }, videoId: video, t: t)
        case .dropped(let ids, let t): editDropped(&doc, ids: ids, t: t)
        case .cleared(let ids, let t): editCleared(&doc, ids: ids, t: t)
        }
    }

    /// Whether a newer one says everything this one did.
    func isReplaced(by new: VaultEdit) -> Bool {
        switch (self, new) {
        case (.place(let a, let k, _, _, _, let t), .place(let b, let l, _, _, _, let u)): t <= u && a["id"] == b["id"] && k == l
        case (.marks(let a, let e, _, let t), .marks(let b, let f, _, let u)): t <= u && a == b && Set(e) == Set(f)
        default: false
        }
    }

    // MARK: Kept as text

    var json: JSON {
        func words(_ l: [String]) -> JSON { .array(l.map(JSON.string)) }
        func pairs(_ l: [SeasonEpisode]) -> JSON { .array(l.map { [JSON($0.season), JSON($0.episode)] }) }
        switch self {
        case .place(let cw, let key, let resume, let finished, let over, let t):
            return ["is": "place", "cw": .object(cw), "key": .string(key), "resume": .object(resume), "finished": .bool(finished), "over": .bool(over), "t": JSON(t)]
        case .marks(let id, let episodes, let on, let t): return ["is": "marks", "id": .string(id), "episodes": pairs(episodes), "on": .bool(on), "t": JSON(t)]
        case .forgotten(let ids, let at, let t): return ["is": "forgotten", "ids": words(ids), "episodes": pairs(at.map { [$0] } ?? []), "t": JSON(t)]
        case .dismissed(let ids, let video, let t): return ["is": "dismissed", "ids": words(ids), "video": JSON(video), "t": JSON(t)]
        case .dropped(let ids, let t): return ["is": "dropped", "ids": words(ids), "t": JSON(t)]
        case .cleared(let ids, let t): return ["is": "cleared", "ids": words(ids), "t": JSON(t)]
        }
    }

    init?(json: JSON) {
        guard let o = json.object, let t = o["t"]?.looseInt else { return nil }
        let ids = o["ids"]?.array?.compactMap(\.text) ?? []
        let episodes = o["episodes"]?.array?.compactMap { p in p[0]?.looseInt.flatMap { s in p[1]?.looseInt.map { SeasonEpisode(season: s, episode: $0) } } } ?? []
        switch o["is"]?.text {
        case "place":
            guard let cw = o["cw"]?.object, let key = o["key"]?.text, let resume = o["resume"]?.object else { return nil }
            self = .place(cw: cw, key: key, resume: resume, finishedMovie: o["finished"] == true, over: o["over"] == true, t: t)
        case "marks":
            guard let id = o["id"]?.text else { return nil }
            self = .marks(id: id, episodes: episodes, on: o["on"] == true, t: t)
        case "forgotten": self = .forgotten(ids: ids, at: episodes.first, t: t)
        case "dismissed": self = .dismissed(ids: ids, videoId: o["video"]?.text, t: t)
        case "dropped": self = .dropped(ids: ids, t: t)
        case "cleared": self = .cleared(ids: ids, t: t)
        default: return nil
        }
    }

    static func text(_ all: [String: [VaultEdit]]) -> String {
        var o = JSON.Object()
        for (p, l) in all where !l.isEmpty { o[p] = .array(l.map(\.json)) }
        return JSON.object(o).serialized
    }

    static func read(_ text: String?) -> [String: [VaultEdit]] {
        var out: [String: [VaultEdit]] = [:]
        for (p, l) in text.flatMap({ try? JSON(parsing: $0) })?.object ?? JSON.Object() { out[p] = l.array?.compactMap(VaultEdit.init(json:)) }
        return out
    }
}

extension Vault {
    /// The oldest go once there are this many: months without a connection.
    private static let mostWaiting = 2000

    /// Changes that have not reached the account yet.
    public func waiting(_ syncId: String) -> Int { loadHeld(); return held[syncId]?.count ?? 0 }
    public var anyWaiting: Bool { loadHeld(); return held.values.contains { !$0.isEmpty } }

    /// Takes the changes in: from here on every read of the profile's lists has them, and they are sent now or
    /// as soon as they can be. False only where this Mac can't open the profile's vault.
    public func keep(_ syncId: String, _ edits: [VaultEdit]) async -> Bool {
        guard usableKey() != nil, harbor.accountId != nil else { return false }
        if edits.isEmpty { return true }
        loadHeld()
        var all = held[syncId] ?? []
        for e in edits {
            all.removeAll { $0.isReplaced(by: e) }
            all.append(e)
        }
        held[syncId] = all.suffix(Self.mostWaiting)
        saveHeld()
        await sendWaiting(syncId)
        return true
    }

    /// Sends what is waiting; what can't go stays.
    @discardableResult
    public func sendWaiting(_ syncId: String) async -> Bool {
        loadHeld()
        // One at a time: a second one would seal the same document over the first.
        guard sending.insert(syncId).inserted else { return false }
        defer { sending.remove(syncId) }
        while let all = held[syncId], !all.isEmpty {
            for section in Set(all.map(\.section)).sorted() {
                let these = all.filter { $0.section == section }
                do {
                    let sent = try await editSealedIf(syncId, section) { doc in
                        let before = doc
                        for e in these { e.apply(to: &doc) }
                        return doc != before
                    }
                    guard sent else { return false }
                } catch {
                    Log.account.warning("\(section, privacy: .public) kept for later: \(Log.kind(error), privacy: .public)")
                    return false
                }
                held[syncId]?.removeAll { these.contains($0) }
                saveHeld()
            }
        }
        held[syncId] = nil
        return true
    }

    public func sendAllWaiting() async { loadHeld(); for p in held.keys.sorted() { await sendWaiting(p) } }

    /// Each account's own: signed in to another one, the first one's changes wait for it to be back.
    private func loadHeld() {
        guard heldFor != harbor.accountId else { return }
        heldFor = harbor.accountId
        held = heldFor.map { VaultEdit.read(store.string("vaultWaiting.\($0)")) } ?? [:]
    }

    private func saveHeld() {
        guard let heldFor else { return }
        let key = "vaultWaiting.\(heldFor)"
        if held.values.allSatisfy(\.isEmpty) { store.remove(key) } else { store.set(VaultEdit.text(held), for: key) }
    }

    /// The document as the account has it, with what is still on its way there.
    func openHeld(_ syncId: String, _ section: String) -> JSON? {
        loadHeld()
        let doc = open(syncId, section)
        guard let these = held[syncId]?.filter({ $0.section == section }), !these.isEmpty else { return doc }
        var next = doc?.object ?? JSON.Object()
        for e in these { e.apply(to: &next) }
        return .object(next)
    }
}
