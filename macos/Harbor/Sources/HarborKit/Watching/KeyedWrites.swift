import Foundation

// The edits the app makes to a profile's sealed sections, and the read of its private Continue
// Watching, kept apart from the vault's sealing and sending so they can be checked on their own.
// The stores are the Mac's keyed stores (keyed-merge.ts): `{ items: { key: { t, v } }, gone }`.

private let dayMs = 24 * 60 * 60 * 1000

/// How long a removal record is kept (GONE_KEEP_MS in keyed-merge.ts).
public let goneKeepMs = 90 * dayMs

/// However recent, no more removal records than this stay or travel (GONE_MAX in keyed-merge.ts).
public let goneMax = 5000

/// One keyed store with `key` written at `t`, or removed at `t` when `value` is nil. A set's
/// entries carry only their time (keyed-merge.ts trackStore).
public func keyedWith(_ store: JSON?, key: String, t: Int, value: JSON?, set: Bool = false) -> JSON {
    let o = store?.object
    var items = o?["items"]?.object ?? JSON.Object()
    var gone = o?["gone"]?.object ?? JSON.Object()
    if let value {
        var entry: JSON.Object = ["t": JSON(t)]
        if !set { entry["v"] = value }
        items[key] = .object(entry)
        gone[key] = nil
    } else {
        items[key] = nil
        gone[key] = JSON(t)
    }
    return .object(["items": .object(items), "gone": .object(gone)])
}

/// When `key` last changed in the store: written, or taken out.
public func keyedTime(_ store: JSON?, _ key: String) -> Int? {
    let written = store?["items"]?[key]?["t"]?.millis, gone = store?["gone"]?[key]?.millis
    return written.map { w in max(w, gone ?? w) } ?? gone
}

/// As `keyedWith`, unless the store has something newer for the key: another device was there since.
func keyedUnlessNewer(_ store: JSON?, key: String, t: Int, value: JSON?) -> JSON? {
    if let had = keyedTime(store, key), had > t { return store }
    return keyedWith(store, key: key, t: t, value: value)
}

/// The payload with every store's removal records aged as the Mac ages them (pruneGone in
/// keyed-merge.ts): none older than 90 days at `now`, and the newest 5000 at most. Records
/// that are not a time are dropped, as the Mac's normalisation does. Fields that are not
/// keyed stores are left alone.
public func pruneRemovals(_ payload: JSON.Object, now: Int) -> JSON.Object {
    var out = JSON.Object()
    for (name, v) in payload {
        guard var store = v.object, let gone = store["gone"]?.object else { out[name] = v; continue }
        var fresh: [(key: String, value: JSON, t: Int)] = []
        for (k, e) in gone {
            if let t = e.millis, t >= now - goneKeepMs { fresh.append((k, e, t)) }
        }
        var kept = fresh
        if fresh.count > goneMax {
            kept = Array(fresh.enumerated().sorted { ($1.element.t, $0.offset) < ($0.element.t, $1.offset) }.prefix(goneMax).map(\.element))
        }
        if kept.count == gone.count { out[name] = v; continue }
        var keptGone = JSON.Object()
        for k in kept { keptGone[k.key] = k.value }
        store["gone"] = .object(keptGone)
        out[name] = .object(store)
    }
    return out
}

/// What a sealed write sends: the payload with its removal records aged, then, if it still does
/// not fit `budget` by `sizeOf`, trimmed. Aging comes first so records that were due to go never
/// cost an entry. Nil when even the trimmed payload does not fit.
public func fitForSend(_ payload: JSON.Object, now: Int, budget: Int, sizeOf: (JSON.Object) -> Int) -> Trimmed? {
    trimToBudget(pruneRemovals(payload, now: now), budget: budget, sizeOf: sizeOf)
}

/// One playback into the profile's Continue Watching and resume point; a finished film leaves both, a
/// finished episode (`over`) its resume point. A newer place from another device stays.
public func editWatching(_ next: inout JSON.Object, id: String, cw: JSON.Object, resumeKey: String, resume: JSON.Object, finishedMovie: Bool, over: Bool = false, t: Int) {
    next["cw"] = keyedUnlessNewer(next["cw"], key: id, t: t, value: finishedMovie ? nil : .object(cw))
    next["resume"] = keyedUnlessNewer(next["resume"], key: resumeKey, t: t, value: finishedMovie || over ? nil : .object(resume))
}

/// The place of a film or of one episode, forgotten under each of the title's ids (resume.ts clearResume). A film's
/// card goes with it (clearLocalCw).
public func editForgotten(_ next: inout JSON.Object, ids: [String], at: SeasonEpisode?, t: Int) {
    for id in ids {
        for key in [placeKey(id, at)] where next["resume"]?["items"]?[key] != nil { next["resume"] = keyedUnlessNewer(next["resume"], key: key, t: t, value: nil) }
        if at == nil, next["cw"]?["items"]?[id] != nil { next["cw"] = keyedUnlessNewer(next["cw"], key: id, t: t, value: nil) }
    }
}

/// A finished episode (`season`/`episode`) or film ticked watched; an earlier "unwatched" for it is taken back.
public func editWatched(_ next: inout JSON.Object, id: String, season: Int?, episode: Int?, t: Int) {
    if let season, let episode {
        let key = "\(id)|\(season)|\(episode)"
        next["episodes"] = keyedWith(next["episodes"], key: key, t: t, value: .object(JSON.Object()), set: true)
        next["unwatched"] = keyedWith(next["unwatched"], key: key, t: t, value: nil)
        next["unwatchedAt"] = keyedWith(next["unwatchedAt"], key: key, t: t, value: nil)
    } else {
        next["movies"] = keyedWith(next["movies"], key: id, t: t, value: .object(JSON.Object()), set: true)
    }
}

/// A watched mark taken back: an episode leaves the watched set and joins the unwatched one,
/// with its time, which wins over Stremio's own tick; a film leaves both of its sets.
public func editUnwatched(_ next: inout JSON.Object, id: String, season: Int?, episode: Int?, t: Int) {
    if let season, let episode {
        let key = "\(id)|\(season)|\(episode)"
        next["episodes"] = keyedWith(next["episodes"], key: key, t: t, value: nil)
        next["watchedAt"] = keyedWith(next["watchedAt"], key: key, t: t, value: nil)
        next["unwatched"] = keyedWith(next["unwatched"], key: key, t: t, value: .object(JSON.Object()), set: true)
        next["unwatchedAt"] = keyedWith(next["unwatchedAt"], key: key, t: t, value: JSON(t))
    } else {
        // The Mac app marks a film under every form of its id.
        for store in ["movies", "flags"] {
            for form in idForms([id]) where form == id || next[store]?["items"]?[form] != nil { next[store] = keyedWith(next[store], key: form, t: t, value: nil) }
        }
    }
}

/// When a film's or an episode's mark last changed, under any of its keys.
func markTime(_ payload: JSON.Object, id: String, at: SeasonEpisode?) -> Int? {
    if let at {
        let key = "\(id)|\(at.season)|\(at.episode)"
        return ["episodes", "unwatched"].compactMap { keyedTime(payload[$0], key) }.max()
    }
    return idForms([id]).flatMap { form in ["movies", "flags"].compactMap { keyedTime(payload[$0], form) } }.max()
}

/// A dismissal at `t` for each id: it hides every entry not newer than it.
public func editDismissed(_ next: inout JSON.Object, ids: [String], videoId: String?, t: Int) {
    var store = next["dismissed"]
    for id in ids {
        var entry: JSON.Object = ["t": JSON(t)]
        if let videoId { entry["v"] = .string(videoId) }
        store = keyedWith(store, key: id, t: t, value: .object(entry))
    }
    next["dismissed"] = store ?? .object(JSON.Object())
}

/// A show given up: off Continue Watching for good, with every place in it (media-context-actions.ts).
public func editDropped(_ next: inout JSON.Object, ids: [String], t: Int) {
    for id in ids {
        if next["cw"]?["items"]?[id] != nil { next["cw"] = keyedWith(next["cw"], key: id, t: t, value: nil) }
        for (key, _) in storeItems(.object(next), "resume") where key == id || key.hasPrefix("\(id)|") { next["resume"] = keyedWith(next["resume"], key: key, t: t, value: nil) }
    }
    editDismissed(&next, ids: ids, videoId: nil, t: t)
}

/// A title taken out of the history: its card, and its place in the film or in every episode. One that another
/// device wrote since stays.
public func editCleared(_ next: inout JSON.Object, ids: [String], t: Int) {
    for id in ids {
        if next["cw"]?["items"]?[id] != nil { next["cw"] = keyedUnlessNewer(next["cw"], key: id, t: t, value: nil) }
        for (key, _) in storeItems(.object(next), "resume") where key == id || key.hasPrefix("\(id)|") { next["resume"] = keyedUnlessNewer(next["resume"], key: key, t: t, value: nil) }
    }
}

/// Titles put in or out of the profile's share of a shared library: one `{ on, t }` per id.
public func editOwnership(_ next: inout JSON.Object, ids: [String], on: Bool, t: Int) {
    var owners = next["owners"]
    for id in ids { owners = keyedWith(owners, key: id, t: t, value: ["on": .bool(on), "t": JSON(t)]) }
    next["owners"] = owners ?? .object(JSON.Object())
}

/// One addon of a profile without a Stremio login, as its sealed library lists it.
public struct AddonEntry: Hashable, Sendable {
    public var url: String
    public var id: String
    public var name: String
    public var order: Int

    public init(url: String, id: String, name: String, order: Int) {
        self.url = url; self.id = id; self.name = name; self.order = order
    }
}

/// The addons of a profile without a Stremio login, in order.
public func addonsOf(_ payload: JSON?) -> [AddonEntry] {
    var out: [AddonEntry] = []
    for (url, e) in storeItems(payload, "addons") {
        guard let v = e["v"]?.object, let id = v["id"]?.content else { continue }
        out.append(AddonEntry(url: url, id: id, name: v["name"]?.content ?? "Addon", order: v["order"]?.millis?.wrappedToInt32 ?? Int(Int32.max)))
    }
    return out.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
}

/// The addon list changed from `before` to `after`: what left is a removal, and only entries
/// that differ are written, so an addon another device added meanwhile stays.
public func editAddons(_ next: inout JSON.Object, before: [AddonEntry], after: [AddonEntry], t: Int) {
    var store = next["addons"]
    let kept = Set(after.map(\.url))
    for a in before where !kept.contains(a.url) { store = keyedWith(store, key: a.url, t: t, value: nil) }
    var had: [String: AddonEntry] = [:]
    for a in addonsOf(.object(next)) where had[a.url] == nil { had[a.url] = a }
    for a in after where had[a.url] != a {
        store = keyedWith(store, key: a.url, t: t, value: [
            "transportUrl": .string(a.url), "id": .string(a.id), "name": .string(a.name), "order": JSON(a.order),
        ])
    }
    if let store { next["addons"] = store }
}

/// A title on the watchlist Harbor keeps, and every id it is known by there.
public struct KeptTitle: Hashable, Sendable {
    public var item: LibItem
    public var forms: [String]
}

/// The watchlist of a profile without a Stremio login; the IMDb id is used where there is one.
public func titlesOf(_ payload: JSON?) -> [KeptTitle] {
    var out: [KeptTitle] = []
    var seen = Set<String>()
    for (key, e) in storeItems(payload, "titles") {
        guard let v = e["v"]?.object else { continue }
        let id = v["imdbId"]?.content.flatMap { $0.startsWith("tt") ? $0 : nil } ?? v["id"]?.content ?? key
        let item = LibItem(
            id: id, name: v["name"]?.content ?? "", type: v["type"]?.content == "movie" ? "movie" : "series", poster: v["poster"]?.content,
            mtime: ISODate.instantText(v["addedAt"]?.millis ?? e["t"]?.millis ?? 0)
        )
        if seen.insert(id).inserted { out.append(KeptTitle(item: item, forms: id == key ? [id] : [id, key])) }
    }
    return out
}

/// Takes off what is now in the profile's Stremio account: titles by any of their ids, addons by address.
public func editCarried(_ next: inout JSON.Object, titles: [String], addons: [String], t: Int) {
    let listed = Set(storeItems(.object(next), "titles").map(\.key))
    for key in titles where listed.contains(key) { next["titles"] = keyedWith(next["titles"], key: key, t: t, value: nil) }
    for url in addons { next["addons"] = keyedWith(next["addons"], key: url, t: t, value: nil) }
}

/// Puts a title on that watchlist, or takes it off under every id it is known by (`forms`).
public func editTitle(_ next: inout JSON.Object, meta m: Meta, forms: [String], on: Bool, t: Int) {
    let known = Set(forms)
    let under = storeItems(.object(next), "titles").filter { key, e in
        known.contains(key) || (e["v"]?.object?["imdbId"]?.content).map(known.contains) == true
    }.map(\.key)
    var store = next["titles"]
    if on {
        if !under.isEmpty { return }
        var v: JSON.Object = ["id": .string(m.id), "type": m.type == "movie" ? "movie" : "series", "name": .string(m.name)]
        if let poster = m.poster { v["poster"] = .string(poster) }
        if let imdb = m.imdbId, imdb.startsWith("tt") { v["imdbId"] = .string(imdb) }
        v["addedAt"] = JSON(t)
        store = keyedWith(store, key: m.id, t: t, value: .object(v))
    } else {
        for key in under + forms { store = keyedWith(store, key: key, t: t, value: nil) }
    }
    if let store { next["titles"] = store }
}

/// The entries of one store of a sealed payload, by key.
public func storeItems(_ payload: JSON?, _ store: String) -> [(key: String, value: JSON.Object)] {
    guard let items = payload?.object?[store]?.object?["items"]?.object else { return [] }
    return items.compactMap { k, v in v.object.map { (k, $0) } }
}

/// A LocalCwEntry (local-cw.ts) as a library item: where the profile last was in a title, finished or not.
private func placeOf(_ key: String, _ e: JSON.Object) -> (t: Int, item: LibItem)? {
    guard let v = e["v"]?.object else { return nil }
    let id = v["id"]?.text ?? key
    let t = v["t"]?.millis ?? e["t"]?.millis ?? 0
    guard let pos = v["positionMs"]?.millis, pos > 0 else { return nil }
    return (t, LibItem(
        id: id, name: v["name"]?.text ?? "", type: v["type"]?.text ?? "movie", poster: v["poster"]?.text,
        mtime: isoOf(t),
        state: LibState(timeOffset: pos, duration: v["durationMs"]?.millis ?? 0, videoId: v["videoId"]?.text ?? id)
    ))
}

/// Where the profile last was in each title it keeps to itself, newest first, finished and dismissed ones too.
public func privatePlacesOf(_ watching: JSON?) -> [LibItem] {
    newestFirst(storeItems(watching, "cw").compactMap { placeOf($0.key, $0.value) })
}

private func newestFirst(_ places: [(t: Int, item: LibItem)]) -> [LibItem] {
    var seen = Set<String>()
    return places.enumerated().sorted { ($1.element.t, $0.offset) < ($0.element.t, $1.offset) }
        .map(\.element.item).filter { seen.insert($0.id).inserted }
}

/// The profile's own Continue Watching (local-cw.ts entries), newest first, without finished or
/// dismissed ones. `watched` is the profile's sealed watched marks; it is asked for only when a
/// film's mark has to be looked up, so a list of episodes opens nothing more. `point` is the
/// watched point the profile chose for a title, if it did.
/// `finished`: a show's finished episode stays, for the row to move on from.
public func privateContinueOf(_ watching: JSON?, point: (String) -> Double? = { _ in nil }, finished: Bool = false, watched: () -> JSON?) -> [LibItem] {
    var dismissed: [String: Int] = [:]
    for (k, e) in storeItems(watching, "dismissed") { dismissed[k] = e["t"]?.millis ?? 0 }
    // A film marked watched hides its saved place unless it was played again after the mark.
    var marks: [String: Int]?
    func filmMark(_ id: String, _ key: String) -> Int {
        if marks == nil {
            let all = watched()
            var found: [String: Int] = [:]
            for store in ["movies", "flags"] { for (k, e) in storeItems(all, store) { found[k] = e["t"]?.millis ?? 0 } }
            marks = found
        }
        return marks?[id] ?? marks?[key] ?? -1
    }
    var kept: [(t: Int, item: LibItem)] = []
    for (key, e) in storeItems(watching, "cw") {
        guard let (t, item) = placeOf(key, e) else { continue }
        let id = item.id
        if (dismissed[key] ?? dismissed[id] ?? -1) >= t { continue }
        guard let place = item.state else { continue }
        // Films follow the film rule (done at 90%, or marked watched); an episode keeps its card until 92%.
        let done = item.type == "movie"
            ? movieDoneWith(timeOffset: place.timeOffset, duration: place.duration, flaggedWatched: filmMark(id, key) >= t, point: point(id))
            : !finished && episodeDoneWith(timeOffset: place.timeOffset, duration: place.duration, point: point(id))
        if !done { kept.append((t, item)) }
    }
    return newestFirst(kept)
}
