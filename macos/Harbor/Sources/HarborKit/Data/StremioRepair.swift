import Foundation

/// Putting a Stremio library right: items whose shape isn't Stremio's own, which its apps can stop on,
/// and anime an earlier build saved under a film's id (stremio-library-repair.ts, anime-cw-repair.ts,
/// stremio-repair.ts).
public struct LibraryRepair: Hashable, Sendable {
    public enum Step: Hashable, Sendable {
        case fetching(Int?)
        case checking(Int)
        case found(Int)
        case sending(Int, of: Int)
    }

    public var total = 0, clean = 0, repaired = 0, beyond = 0

    public static func namesKey(_ user: String) -> String { "libraryNames.\(user)" }

    static func isAnime(_ id: String?) -> Bool { id?.prefixMatch(of: /(kitsu|mal|anilist|anidb):/) != nil }

    /// The item with Stremio's fields alone, each of its kind; nil without an id.
    static func normal(_ raw: JSON, now: Int) -> JSON.Object? {
        guard let r = raw.object, let id = r["_id"]?.string else { return nil }
        let state = r["state"]?.object ?? JSON.Object(), hints = r["behaviorHints"]?.object ?? JSON.Object()
        func text(_ v: JSON?) -> JSON { v?.string.map(JSON.string) ?? .null }
        func number(_ v: JSON?) -> JSON { if let v, case .number = v { v } else { 0 } }
        func yes(_ v: JSON?) -> JSON { .bool(v == true) }
        let shape = r["posterShape"]?.string ?? ""
        return [
            "_id": .string(id), "name": .string(r["name"]?.string ?? ""), "type": .string(r["type"]?.string ?? "movie"), "poster": text(r["poster"]),
            "posterShape": .string(["square", "landscape", "poster"].contains(shape) ? shape : "poster"),
            "removed": yes(r["removed"]), "temp": yes(r["temp"]), "_ctime": text(r["_ctime"]), "_mtime": .string(r["_mtime"]?.string ?? isoOf(now)),
            "state": [
                "lastWatched": text(state["lastWatched"]), "timeWatched": number(state["timeWatched"]), "timeOffset": number(state["timeOffset"]),
                "overallTimeWatched": number(state["overallTimeWatched"]), "timesWatched": number(state["timesWatched"]),
                "flaggedWatched": number(state["flaggedWatched"]), "duration": number(state["duration"]),
                "video_id": .string(state["video_id"]?.string ?? state["videoId"]?.string ?? "").orNull(state["video_id"]?.string == nil && state["videoId"]?.string == nil),
                "watched": watched(state["watched"]), "lastVidReleased": text(state["lastVidReleased"]), "noNotif": yes(state["noNotif"]),
            ],
            "behaviorHints": [
                "defaultVideoId": text(hints["defaultVideoId"]), "featuredVideoId": text(hints["featuredVideoId"]), "hasScheduledVideos": yes(hints["hasScheduledVideos"]),
            ],
        ]
    }

    /// `anchor:length:bits`; one without a length can't be read by anyone.
    private static func watched(_ v: JSON?) -> JSON {
        guard let s = v?.string else { return .null }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        return parts.count >= 3 && JS.parseInt(Array(parts[parts.count - 2].utf16)[...]) != nil ? .string(s) : .null
    }

    /// Saved under a film's or a show's id, though an episode of an anime was played.
    static func misplaced(_ item: JSON.Object) -> Bool {
        guard item["_id"]?.string?.wholeMatch(of: /tt\d+/) != nil, item["removed"] != true || item["temp"] == true else { return false }
        return isAnime(item["state"]?["video_id"]?.string)
    }
}

private extension JSON {
    func orNull(_ none: Bool) -> JSON { none ? .null : self }
}

extension StremioAPI {
    private func everything(_ authKey: String, step: @Sendable (LibraryRepair.Step) async -> Void = { _ in }) async throws -> [JSON] {
        await step(.fetching(nil))
        let ids = (try await call("datastoreMeta", ["authKey": .string(authKey), "collection": "libraryItem"]).array ?? []).compactMap { $0[0] }
        guard !ids.isEmpty else { return [] }
        await step(.fetching(ids.count))
        let items = try await call("datastoreGet", ["authKey": .string(authKey), "collection": "libraryItem", "ids": .array(ids), "all": true])
        guard let items = items.array else { throw unexpectedAnswer() }
        return items
    }

    /// Writes back, in Stremio's own shape, every item that isn't in it. The others are left alone.
    public func repairLibrary(_ authKey: String, step: @Sendable (LibraryRepair.Step) async -> Void = { _ in }) async throws -> LibraryRepair {
        let items = try await everything(authKey, step: step)
        var out = LibraryRepair(total: items.count)
        guard !items.isEmpty else { return out }
        await step(.checking(items.count))
        var changes: [JSON] = []
        for raw in items {
            guard let normal = LibraryRepair.normal(raw, now: now()) else { out.beyond += 1; continue }
            // Anime under its own id never goes to the cloud unless it is being taken out of it.
            if LibraryRepair.isAnime(normal["_id"]?.string), normal["removed"] != true { continue }
            if .object(normal) != raw { changes.append(.object(normal)) }
        }
        await step(.found(changes.count))
        for i in stride(from: 0, to: changes.count, by: 25) {
            let part = Array(changes[i..<min(i + 25, changes.count)])
            defer { changed(authKey, part.compactMap { $0["_id"]?.text }) }
            _ = try await call("datastorePut", ["authKey": .string(authKey), "collection": "libraryItem", "changes": .array(part)])
            out.repaired += part.count
            await step(.sending(out.repaired, of: changes.count))
        }
        out.clean = items.count - changes.count - out.beyond
        return out
    }

    public func misplacedAnime(_ authKey: String) async throws -> [JSON.Object] {
        try await everything(authKey).compactMap(\.object).filter(LibraryRepair.misplaced)
    }

    /// Takes these out of the library; playing them again saves them under the right id. How many went.
    public func takeOut(_ authKey: String, _ items: [JSON.Object]) async throws -> Int {
        var gone = 0
        var failed: Error?
        for item in items {
            do {
                try await put(authKey, item.merging(["removed": true, "temp": false, "_mtime": .string(isoOf(now()))]))
                gone += 1
            } catch { failed = error }
        }
        if gone == 0, let failed { throw failed }
        return gone
    }

    /// Titles with a place kept or never saved, whose name isn't what the title is called: an early build
    /// wrote some under another's name. `called` gives a title's own name and poster.
    public func repairNames(_ authKey: String, _ items: [LibItem], called: @escaping @Sendable (LibItem) async -> (name: String, poster: String?)?) async -> Int {
        func plain(_ s: String) -> String { String(s.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }) }
        let touched = items.filter { ($0.state?.timeOffset ?? 0) > 0 || ($0.temp && $0.state != nil) }.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(150)
        let next = Locked(touched[...])
        return await withTaskGroup(of: Int.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    var done = 0
                    while !Task.isCancelled, let item = next.withLock({ $0.popFirst() }) {
                        guard let title = await called(item), !title.name.isEmpty, plain(title.name) != plain(item.name),
                              let fresh = try? await stored(authKey, item.id), plain(title.name) != plain(fresh["name"]?.string ?? "") else { continue }
                        // Not among the changes of today: its time stays.
                        if (try? await put(authKey, fresh.merging(["name": .string(title.name), "poster": title.poster.map(JSON.string) ?? fresh["poster"] ?? .null]))) != nil { done += 1 }
                    }
                    return done
                }
            }
            return await group.reduce(0, +)
        }
    }
}
