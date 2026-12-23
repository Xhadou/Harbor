import Foundation
import Synchronization

/// lib/debrid/torbox.ts, the only one of the five Harbor can tell to fetch a torrent.
struct TorBox: DebridService {
    let slug = DebridSlug.tb
    let key: String
    let http: HTTPClient
    let pause: DebridPause
    private let known: Known
    private static let base = "https://api.torbox.app/v1/api"

    /// The torrents asked for before, by hash, so they aren't looked up again.
    private final class Known: Sendable {
        let ids = Mutex<[String: Int]>([:])
        subscript(hash: String) -> Int? {
            get { ids.withLock { $0[hash] } }
            set { ids.withLock { $0[hash] = newValue } }
        }
    }

    init(key: String, http: HTTPClient, pause: DebridPause) { self.key = key; self.http = http; self.pause = pause; known = Known() }

    var queues: Bool { true }

    private var headers: [String: String] { ["Authorization": "Bearer \(key)", "Accept": "application/json"] }

    private func read(_ r: HTTPRequest) async throws(DebridFailure) -> JSON {
        let a = try await DebridCall.send(http, r)
        if a.status == 401 || a.status == 403 { throw DebridFailure("unauthorized", status: a.status) }
        if a.status == 402 || a.status == 429, let f = DebridCall.common(a.status) { throw f }
        guard a.ok else { throw DebridFailure(a.json?["detail"].text ?? a.json?["error"].text ?? "http-\(a.status)", status: a.status) }
        guard let j = a.json else { throw DebridFailure("parse-error", status: a.status) }
        return j["data"] ?? .null
    }

    private func get(_ path: String) async throws(DebridFailure) -> JSON { try await read(HTTPRequest("GET", Self.base + path, headers: headers)) }

    func account() async throws -> DebridAccount {
        let u = try await get("/user/me")
        return DebridAccount(slug: slug, username: u["customer"].text ?? u["email"].text, email: u["email"].text, premium: (u["plan"].looseInt ?? 0) > 0,
                             premiumUntil: DebridCall.seconds(u["premium_expires_at"].text))
    }

    func cached(_ hashes: [String]) async -> Set<String> {
        await DebridCall.inBatches(hashes, of: 25) { batch in
            let query = (batch.map { ("hash", $0) } + [("format", "object"), ("list_files", "false")]).map { "\($0)=\($1.queryEncoded)" }.joined(separator: "&")
            let data = try await get("/torrents/checkcached?\(query)"), asked = Set(batch)
            var out: Set<String> = []
            if let o = data.object {
                for (k, v) in o where !v.isNull && v.bool != false { out.insert((v.object?.text("hash") ?? k).lowercased()) }
            } else {
                for item in data.array ?? [] { if let h = item["hash"].text { out.insert(h.lowercased()) } }
            }
            return out.intersection(asked)
        }
    }

    // MARK: The account's torrents

    private struct Torrent {
        var id: Int, hash: String, name: String, size: Double?, progress: Double, state: String, ready: Bool, files: [File]
        /// 2: here, 0: will never be, 1: on its way.
        var rank: Int { ready ? 2 : ["error", "stalled"].contains(state) ? 0 : 1 }

        init?(_ j: JSON) {
            guard let id = j["id"].looseInt else { return nil }
            self.id = id; hash = (j["hash"].text ?? "").lowercased(); name = j["name"].text ?? ""; size = j["size"].looseDouble
            progress = j["progress"].looseDouble ?? 0; state = j["download_state"].text ?? ""
            ready = j["download_finished"].looseBool == true || j["download_present"].looseBool == true
            files = (j["files"].array ?? []).compactMap { f in
                f["id"].looseInt.map { File(id: $0, name: f["name"].text, short: f["short_name"].text, size: f["size"].looseDouble ?? 0) }
            }
        }
    }

    private struct File { var id: Int, name: String?, short: String?, size: Double }

    private func list() async throws -> [Torrent] { (try await get("/torrents/mylist?bypass_cache=true").array ?? []).compactMap(Torrent.init) }

    /// The best of the account's copies; more of the same are taken off it.
    private func have(_ hash: String) async -> Torrent? {
        guard let all = try? await list() else { return nil }
        let same = all.filter { $0.hash == hash }.sorted { a, b in
            a.rank != b.rank ? a.rank > b.rank : a.progress != b.progress ? a.progress > b.progress : a.id < b.id
        }
        guard let best = same.first else { return nil }
        let gone = best.rank == 0 ? same : Array(same.dropFirst())
        if !gone.isEmpty { Task.detached { await remove(gone.map(\.id)) } }
        return best.rank == 0 ? nil : best
    }

    private func remove(_ ids: [Int]) async {
        for id in ids.prefix(15) {
            _ = try? await http.send(.json("POST", Self.base + "/torrents/controltorrent", ["torrent_id": JSON(id), "operation": "delete"], headers: headers))
        }
        await DebridLibraryCache.shared.forget(slug, key)
    }

    private func add(_ hash: String, queued: Bool) async throws -> Int {
        let made = try await read(.form(Self.base + "/torrents/createtorrent", [("magnet", DebridCall.magnet(hash)), ("allow_zip", "false"), ("as_queued", queued ? "true" : "false")], headers: headers))
        guard let id = made["torrent_id"].looseInt ?? made["queued_id"].looseInt else { throw DebridFailure("no-id") }
        known[hash] = id
        return id
    }

    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink {
        let hash = hash.lowercased()
        var before = known[hash]
        if before == nil, let here = await have(hash) { known[hash] = here.id; before = here.id }
        if let before {
            do { return try await finish(before, fileIdx, episode, mayBeGone: true) } catch let f as DebridFailure where f.code == "missing" { known[hash] = nil }
        }
        return try await finish(add(hash, queued: false), fileIdx, episode, mayBeGone: false)
    }

    private func finish(_ id: Int, _ fileIdx: Int?, _ episode: EpisodeHint?, mayBeGone: Bool) async throws -> DebridLink {
        for attempt in 0..<30 {
            if Task.isCancelled { throw DebridFailure.aborted }
            guard let t = Torrent(try await get("/torrents/mylist?id=\(id)&bypass_cache=true")) else {
                if mayBeGone, attempt >= 1 { throw DebridFailure("missing") }
                try await pause(1000)
                continue
            }
            if t.ready {
                let f = try DebridCall.pick(t.files, fileIdx, episode, name: { $0.name ?? $0.short ?? "" }, size: \.size)
                let url = try await get("/torrents/requestdl?token=\(key.queryEncoded)&torrent_id=\(id)&file_id=\(f.id)&zip_link=false").string
                guard let url, !url.isEmpty else { throw DebridFailure("no-link") }
                return DebridLink(url: url, filename: f.name, filesize: f.size)
            }
            if t.rank == 0 { throw DebridFailure(t.state) }
            try await pause(1000)
        }
        throw DebridFailure("still-downloading")
    }

    func queue(hash: String) async throws {
        let hash = hash.lowercased()
        if let here = await have(hash) { known[hash] = here.id; return }
        _ = try await add(hash, queued: true)
        await DebridLibraryCache.shared.forget(slug, key)
    }

    func library() async throws -> [DebridEntry] {
        if let kept = await DebridLibraryCache.shared.get(slug, key) { return kept }
        let out = try await list().filter(\.ready).map { t in
            DebridEntry(slug: slug, id: String(t.id), hash: t.hash, name: t.name, size: t.size,
                        files: t.files.map { .init(id: String($0.id), name: $0.short ?? $0.name ?? "", size: $0.size) })
        }
        await DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
