import Foundation
import Synchronization

// What the app changes in a title's item in the Stremio library, apart from the sending, so that a change
// Stremio could not be told keeps and goes out later (stremio-write-queue.ts).

/// One change to a title's stored item. The item is edited, never written anew, so what this app does not
/// model survives; one that is not stored yet is kept as removed + temp, so nothing here adds to the library.
public struct StremioEdit: Hashable, Sendable {
    public enum What: Hashable, Sendable {
        case progress(videoId: String, offsetMs: Int, durationMs: Int, videos: [Video], point: Double?)
        case film(Bool)
        case episodes([SeasonEpisode], Bool, videos: [Video])
        /// Off Continue Watching: the place is forgotten, the history kept.
        case cleared
    }

    public var id: String
    public var type: String
    public var name: String
    public var poster: String?
    /// When it was made; the item says so too.
    public var t: Int
    public var what: What

    public init(id: String, type: String, name: String, poster: String?, t: Int, what: What) {
        self.id = id; self.type = type; self.name = name; self.poster = poster; self.t = t; self.what = what
    }

    /// The item with the change in it; nil when there is nothing to write.
    public func applied(to existing: JSON.Object?) -> JSON.Object? {
        switch what {
        case .progress(let video, let offset, let duration, let videos, let point): progress(existing, video, offset, duration, videos, point)
        case .film(let on):
            // Marked watched, its place is forgotten too: a card built from saved progress alone would otherwise stay on Continue Watching.
            edited(existing, create: on) { old in
                var set: JSON.Object = ["flaggedWatched": JSON(on ? 1 : 0), "timesWatched": JSON(on ? max(1, StremioAPI.num(old, "timesWatched")) : 0)]
                if on { set["timeOffset"] = 0 }
                return set
            }
        case .episodes(let episodes, let on, let videos):
            // Not written when the stored field can't be lined up with `videos`. The episode the saved place belongs
            // to forgets it: ticked, its card leaves Continue Watching; unticked, it starts from the beginning.
            edited(existing, create: on) { old in
                var set = JSON.Object()
                let field = old["watched"]?.text.flatMap { $0.isEmpty ? nil : $0 }
                if var keys = WatchedBits.decode(field, videos, strict: true) {
                    let had = keys, these = episodes.map { "\($0.season):\($0.episode)" }
                    if on { keys.formUnion(these) } else { keys.subtract(these) }
                    if keys != had, let encoded = WatchedBits.encode(keys, videos) { set["watched"] = .string(encoded) }
                }
                let saved = seasonEpisode(id, old["video_id"]?.text)
                if let saved, episodes.contains(saved), (old["timeOffset"]?.text.flatMap(Double.init) ?? 0) > 0 { set["timeOffset"] = 0 }
                return set.isEmpty ? nil : set
            }
        case .cleared:
            // A show without a place is on the row for its finished episode: that mark is what keeps it there.
            edited(existing, create: false) { old in type == "movie" || StremioAPI.num(old, "timeOffset") > 0 ? ["timeOffset": 0] : ["timeOffset": 0, "flaggedWatched": 0] }
        }
    }

    /// `change` gets the item's state and gives the fields to set (the Mac's putWithState).
    private func edited(_ existing: JSON.Object?, create: Bool, _ change: (JSON.Object) -> JSON.Object?) -> JSON.Object? {
        if existing == nil && !create { return nil }
        let at = isoOf(t), old = StremioAPI.blankState.merging(existing?["state"]?.object ?? JSON.Object())
        guard let set = change(old) else { return nil }
        let state = old.merging(set)
        return existing.map { $0.merging(["_mtime": .string(at), "state": .object(state)]) }
            ?? StremioAPI.newItem(id: id, name: name, type: type, poster: poster, removed: true, temp: true, at: at, state: state)
    }

    /// A replay restarts the count (stremio-core constants.rs).
    private static let rewatchResumeMs = 45_000

    /// Where playback stopped, with the Mac's rules (use-stremio-sync.ts, after stremio-core): past 70% the video
    /// counts as watched once (timesWatched, flaggedWatched) and a series episode is ticked in the item's watched
    /// field when `videos` is the series' episode list. Playing a title never adds it to the library.
    /// With a watched `point` chosen, that is the one mark for both watched and finished.
    private func progress(_ existing: JSON.Object?, _ videoId: String, _ offsetMs: Int, _ durationMs: Int, _ videos: [Video], _ point: Double?) -> JSON.Object {
        let at = isoOf(t)
        let old = existing?["state"]?.object ?? JSON.Object()
        let ratio = durationMs > 0 ? Double(offsetMs) / Double(durationMs) : 0
        let series = type != "movie"
        let prevVideo = old["video_id"]?.text
        let videoChanged = prevVideo != nil && prevVideo != videoId
        let nowFlagged = countsAsWatched(offsetMs: offsetMs, durationMs: durationMs, point: point)
        let meaningfulResume = offsetMs >= Self.rewatchResumeMs && ratio < (point ?? cwWatchedRatio)
        let prevFlagged = videoChanged || meaningfulResume ? 0 : StremioAPI.num(old, "flaggedWatched")
        let times = StremioAPI.num(old, "timesWatched"), timesWatched = nowFlagged && prevFlagged == 0 ? times + 1 : times
        let watched = old["watched"]?.text.flatMap { $0.isEmpty ? nil : $0 }
        // Anime ids keep their marks off the cloud, as on the Mac.
        let ticked = nowFlagged && series && id.startsWith("tt") && !videos.isEmpty ? WatchedBits.withWatched(watched, videos, videoId: videoId) : nil
        let state = StremioAPI.blankState.merging(old).merging([
            "lastWatched": .string(at),
            "timeOffset": JSON(positionFinished(timeOffset: offsetMs, duration: durationMs, point: point) ? 0 : offsetMs),
            "duration": JSON(durationMs),
            "video_id": .string(videoId),
            "timeWatched": JSON(offsetMs),
            "overallTimeWatched": JSON(StremioAPI.num(old, "overallTimeWatched") + (videoChanged ? StremioAPI.num(old, "timeWatched") : 0)),
            "timesWatched": JSON(timesWatched),
            "flaggedWatched": JSON(nowFlagged ? 1 : prevFlagged),
            "watched": JSON(ticked ?? watched),
        ])
        // A title outside the library is kept as removed + temp, which Continue Watching still
        // shows; one that was never finished stays out of the library (the Mac's rule).
        var removed = StremioAPI.strictBool(existing, "removed") ?? true
        var temp = StremioAPI.strictBool(existing, "temp") ?? true
        if temp && timesWatched == 0 { removed = true }
        if removed { temp = true }
        return existing.map {
            $0.merging(["removed": .bool(removed), "temp": .bool(temp), "_mtime": .string(at), "state": .object(state)])
        } ?? StremioAPI.newItem(id: id, name: name, type: series ? "series" : "movie", poster: poster, removed: removed, temp: temp, at: at, state: state)
    }

    /// The library with the change in it, unless its item has changed since.
    public func over(_ library: [LibItem]) -> [LibItem] {
        let i = library.firstIndex { $0.id == id }, there = i.map { library[$0].stored }
        guard !StremioWaiting.isOld(self, beside: there), let item = applied(to: there).flatMap({ LibItem(json: .object($0)) }) else { return library }
        var out = library
        if let i { out[i] = item } else { out.append(item) }
        return out
    }

    // MARK: Kept as text

    var json: JSON {
        func list(_ v: [Video]) -> JSON {
            .array(v.map { v in
                var o: JSON.Object = ["id": .string(v.id), "season": JSON(v.season), "episode": JSON(v.episode)]
                if let r = v.released { o["released"] = .string(r) }
                return .object(o)
            })
        }
        var o: JSON.Object = ["id": .string(id), "type": .string(type), "name": .string(name), "t": JSON(t)]
        if let poster { o["poster"] = .string(poster) }
        switch what {
        case .progress(let video, let offset, let duration, let videos, let point):
            o["is"] = "progress"; o["videoId"] = .string(video); o["ms"] = JSON(offset); o["duration"] = JSON(duration)
            // The list is only for the tick.
            if countsAsWatched(offsetMs: offset, durationMs: duration, point: point) { o["videos"] = list(videos) }
            if let point { o["point"] = JSON(point) }
        case .film(let on): o["is"] = "film"; o["on"] = .bool(on)
        case .episodes(let episodes, let on, let videos):
            o["is"] = "episodes"; o["on"] = .bool(on); o["videos"] = list(videos)
            o["episodes"] = .array(episodes.map { [JSON($0.season), JSON($0.episode)] })
        case .cleared: o["is"] = "cleared"
        }
        return .object(o)
    }

    init?(json: JSON) {
        guard let o = json.object, let id = o["id"]?.text, let t = o["t"]?.looseInt else { return nil }
        let videos = (o["videos"]?.array ?? []).compactMap { $0.object.map(Video.init(json:)) }
        let what: What
        switch o["is"]?.text {
        case "progress":
            guard let video = o["videoId"]?.text, let ms = o["ms"]?.looseInt, let whole = o["duration"]?.looseInt else { return nil }
            what = .progress(videoId: video, offsetMs: ms, durationMs: whole, videos: videos, point: o["point"]?.looseDouble)
        case "film": what = .film(o["on"] == true)
        case "episodes":
            what = .episodes((o["episodes"]?.array ?? []).compactMap { p in p[0]?.looseInt.flatMap { s in p[1]?.looseInt.map { SeasonEpisode(season: s, episode: $0) } } }, o["on"] == true, videos: videos)
        case "cleared": what = .cleared
        default: return nil
        }
        self.init(id: id, type: o["type"]?.text ?? "", name: o["name"]?.text ?? "", poster: o["poster"]?.text, t: t, what: what)
    }
}

/// One playback's saves to Stremio. A place another device saved while this one played, well past ours, is
/// not written over (use-stremio-sync.ts).
public final class StremioVisit: Sendable {
    /// How far behind the other place ours has to be.
    static let ahead = 60_000

    private let began: Int
    private let ours = Mutex<Set<Int>>([])

    public init(began: Int) { self.began = began }

    func wrote(_ item: JSON.Object) { if let t = item["_mtime"]?.text.map(isoMs) { ours.withLock { _ = $0.insert(t) } } }

    public func isBehind(_ existing: JSON.Object?, _ edit: StremioEdit) -> Bool {
        guard case .progress(let video, let offset, _, _, _) = edit.what, let existing, let state = existing["state"]?.object,
              state["video_id"]?.text == video, let t = existing["_mtime"]?.text.map(isoMs), t > began, !ours.withLock({ $0.contains(t) }) else { return false }
        return StremioAPI.num(state, "timeOffset") > offset + Self.ahead
    }
}

/// The changes Stremio has not been told yet, by whose login they go with. The login itself is not kept here.
public final class StremioWaiting: Sendable {
    public struct Item: Hashable, Sendable {
        /// The profile that holds the login.
        public var holder: String
        public var edit: StremioEdit
    }

    private static let key = "stremioWaiting", most = 500
    private let store: any Store
    private let held: Mutex<[Item]>

    public init(_ store: any Store) {
        self.store = store
        let all = store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array ?? []
        held = Mutex(all.compactMap { j in j["holder"]?.text.flatMap { h in j["edit"].flatMap(StremioEdit.init(json:)).map { Item(holder: h, edit: $0) } } })
    }

    public var all: [Item] { held.withLock { $0 } }
    public func of(_ holder: String) -> [StremioEdit] { all.filter { $0.holder == holder }.map(\.edit) }

    public func forget(_ holder: String) { change { l in l.removeAll { $0.holder == holder } } }

    public func keep(_ holder: String, _ edit: StremioEdit) {
        change { l in
            l.removeAll { $0.holder == holder && $0.edit.id == edit.id && $0.edit.t <= edit.t && Self.replaces(edit.what, $0.edit.what) }
            l.append(Item(holder: holder, edit: edit))
            l = l.suffix(Self.most)
        }
    }

    /// A newer place in a title stands for the older one; so does one taken off Continue Watching.
    private static func replaces(_ new: StremioEdit.What, _ old: StremioEdit.What) -> Bool {
        switch (new, old) {
        case (.progress(let a, _, _, _, _), .progress(let b, let ms, let whole, _, let point)): a == b || !countsAsWatched(offsetMs: ms, durationMs: whole, point: point)
        case (.film, .film), (.cleared, .cleared): true
        case (.cleared, .progress(_, let ms, let whole, _, let point)): !countsAsWatched(offsetMs: ms, durationMs: whole, point: point)
        case (.episodes(let a, _, _), .episodes(let b, _, _)): Set(a) == Set(b)
        default: false
        }
    }

    /// It got there.
    public func settle(_ holder: String, _ edit: StremioEdit) { change { $0.removeAll { $0.holder == holder && $0.edit == edit } } }

    public func forget(_ holders: Set<String>) { change { $0.removeAll { holders.contains($0.holder) } } }

    private func change(_ edit: (inout [Item]) -> Void) {
        held.withLock { l in
            edit(&l)
            if l.isEmpty { store.remove(Self.key) } else { store.set(JSON.array(l.map { ["holder": .string($0.holder), "edit": $0.edit.json] }).serialized, for: Self.key) }
        }
    }

    /// Whether the stored item was changed at or after the moment the change was made, to the second as Stremio keeps
    /// it: then the change is let go (flushWriteQueue).
    public static func isOld(_ edit: StremioEdit, beside existing: JSON.Object?) -> Bool {
        (existing?["_mtime"]?.text.map(isoMs) ?? 0) / 1000 >= edit.t / 1000
    }

    /// Sends the changes of one login in the order they were made. False when Stremio couldn't be reached and it is
    /// worth trying again soon; what it refused stays for the next launch, or the next sign-in.
    @discardableResult
    public func send(_ holder: String, _ key: String, _ api: StremioAPI) async -> Bool {
        var written: [String: Int] = [:]
        for next in all.filter({ $0.holder == holder }).sorted(by: { $0.edit.t < $1.edit.t }) {
            let e = next.edit
            do {
                let there = try await api.stored(key, e.id)
                // What was written a moment ago is this queue's own.
                let own = written[e.id].map { $0 == (there?["_mtime"]?.text.map(isoMs) ?? 0) } ?? false
                if own || !Self.isOld(e, beside: there), let item = e.applied(to: there) {
                    try await api.put(key, item)
                    written[e.id] = item["_mtime"]?.text.map(isoMs)
                }
                change { $0.removeAll { $0 == next } }
            } catch is StremioRefused { continue } catch { return false }
        }
        return true
    }

    /// The library as it will be once everything here is sent.
    public func over(_ library: [LibItem], of holder: String) -> [LibItem] {
        of(holder).sorted { $0.t < $1.t }.reduce(library) { $1.over($0) }
    }
}

extension LibItem {
    /// The item as Stremio keeps it, as far as this app reads it.
    var stored: JSON.Object {
        var o: JSON.Object = ["_id": .string(id), "name": .string(name), "type": .string(type), "poster": JSON(poster), "removed": .bool(removed), "temp": .bool(temp), "_mtime": .string(mtime)]
        if let s = state {
            o["state"] = ["timeOffset": JSON(s.timeOffset), "duration": JSON(s.duration), "video_id": JSON(s.videoId), "season": s.season.map { JSON($0) } ?? .null, "episode": s.episode.map { JSON($0) } ?? .null,
                          "flaggedWatched": JSON(s.flaggedWatched), "timesWatched": JSON(s.timesWatched), "watched": JSON(s.watched), "lastWatched": JSON(s.lastWatched), "overallTimeWatched": JSON(s.timeWatched)]
        }
        return o
    }
}
