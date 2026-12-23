import Foundation

/// Torrents through a profile's TorBox account (lib/debrid/torbox.ts): what it holds already, a link to
/// play one from, and telling it to fetch one. Nothing in the account is ever deleted.
public struct TorBoxDebrid: Sendable {
    public enum Failure: Error, Hashable, Sendable {
        case unauthorized, notPremium, rateLimited, unreachable, stillDownloading, wrongEpisode, noLink
        /// TorBox's own word for it.
        case other(String)
    }

    struct Torrent: Hashable, Sendable {
        var id: Int, hash: String, done: Bool, failed: Bool, progress: Double
        var files: [File]
        fileprivate var rank: Int { done ? 2 : failed ? 0 : 1 }
    }
    struct File: Hashable, Sendable { var id: Int, name: String, size: Double }

    private static let films = [".mkv", ".mp4", ".avi", ".mov", ".webm", ".m4v", ".ts", ".m2ts", ".wmv", ".flv", ".mpg", ".mpeg", ".ogv", ".3gp"]
    private let key: String
    private let http: HTTPClient
    private let base: String
    private let pause: Duration

    public init(key: String, http: HTTPClient, base: String = "https://api.torbox.app/v1/api", pause: Duration = .seconds(1)) {
        self.key = key; self.http = http; self.base = base; self.pause = pause
    }

    private func ask(_ path: String, form: [(String, String)]? = nil) async throws -> JSON {
        let headers = ["Authorization": "Bearer \(key)", "Accept": "application/json"]
        let r: HTTPResponse
        do {
            r = try await http.send(form.map { .form(base + path, $0, headers: headers) } ?? HTTPRequest("GET", base + path, headers: headers))
        } catch is CancellationError { throw CancellationError() } catch { throw Failure.unreachable }
        switch r.status {
        case 401, 403: throw Failure.unauthorized
        case 402: throw Failure.notPremium
        case 429: throw Failure.rateLimited
        case 200..<300: return r.json?["data"] ?? .null
        default: throw Failure.other(r.json?["detail"]?.string ?? r.json?["error"]?.string ?? "http-\(r.status)")
        }
    }

    /// Which of the torrents TorBox has ready to play, lowercase. A batch it does not answer counts as not cached.
    public func cached(_ hashes: [String]) async -> Set<String> {
        let all = Array(Set(hashes.map { $0.lowercased() })).sorted()
        return await withTaskGroup(of: Set<String>.self) { group in
            for from in stride(from: 0, to: all.count, by: 25) {
                let batch = Array(all[from..<min(from + 25, all.count)])
                group.addTask {
                    let query = batch.map { "hash=\($0.queryEncoded)" }.joined(separator: "&")
                    guard let data = try? await ask("/torrents/checkcached?\(query)&format=object&list_files=false") else { return [] }
                    var said: [String] = data.array?.compactMap { $0["hash"]?.string } ?? []
                    for (k, v) in data.object ?? JSON.Object() {
                        if v.object != nil { said.append(v["hash"]?.string ?? k) } else if v != .null, v != .bool(false) { said.append(k) }
                    }
                    return Set(said.map { $0.lowercased() }).intersection(batch)
                }
            }
            return await group.reduce(into: []) { $0.formUnion($1) }
        }
    }

    /// The torrents in the account that are ready, by hash.
    public func library() async throws -> Set<String> { Set(try await list().filter(\.done).map(\.hash).filter { !$0.isEmpty }) }

    private func list() async throws -> [Torrent] { (try await ask("/torrents/mylist?bypass_cache=true").array ?? []).compactMap(Self.torrent) }

    private static func torrent(_ j: JSON) -> Torrent? {
        guard let id = j["id"]?.looseInt else { return nil }
        let state = j["download_state"]?.string
        return Torrent(
            id: id, hash: (j["hash"]?.string ?? "").lowercased(), done: j["download_finished"]?.looseBool == true || j["download_present"]?.looseBool == true,
            failed: state == "error" || state == "stalled", progress: j["progress"]?.looseDouble ?? 0,
            files: (j["files"]?.array ?? []).compactMap { f in f["id"]?.looseInt.map { File(id: $0, name: f["name"]?.string ?? f["short_name"]?.string ?? "", size: f["size"]?.looseDouble ?? 0) } })
    }

    /// The account's own copy of a torrent, the furthest along; not one that failed.
    private func own(_ hash: String) async throws -> Torrent? {
        try await list().filter { $0.hash == hash && !$0.failed }.max { a, b in (a.rank, a.progress, -a.id) < (b.rank, b.progress, -b.id) }
    }

    private func add(_ t: TorrentSource, queued: Bool) async throws -> Int {
        let j = try await ask("/torrents/createtorrent", form: [("magnet", t.magnet), ("allow_zip", "false"), ("as_queued", queued ? "true" : "false")])
        guard let id = j["torrent_id"]?.looseInt ?? j["queued_id"]?.looseInt else { throw Failure.noLink }
        return id
    }

    /// Tells TorBox to fetch a torrent, unless it is in the account already.
    public func queue(_ t: TorrentSource) async throws {
        if (try? await own(t.infoHash)) == nil { _ = try await add(t, queued: true) }
    }

    /// Where the torrent's file plays from, for a while; waits up to half a minute for one TorBox is only now taking in.
    public func link(_ t: TorrentSource, episode: EpisodeHint?) async throws -> String {
        let id = if let known = (try? await own(t.infoHash)) ?? nil { known.id } else { try await add(t, queued: false) }
        var ready: Torrent?
        for turn in 0..<30 {
            if turn > 0 { try await Task.sleep(for: pause) }
            let j = try await ask("/torrents/mylist?id=\(id)&bypass_cache=true")
            guard let now = Self.torrent(j.array?.first ?? j) else { continue }
            if now.done { ready = now; break }
            if now.failed { throw Failure.other("stalled") }
        }
        guard let ready else { throw Failure.stillDownloading }
        let fields = EpisodeFileFields<File>(name: \.name, size: \.size, isVideo: { name in Self.films.contains { name.lowercased().hasSuffix($0) } })
        guard case .file(let file) = EpisodeFile.pick(ready.files, fileIdx: t.fileIdx, hint: episode, fields: fields) else { throw Failure.wrongEpisode }
        let link = try await ask("/torrents/requestdl?token=\(key.queryEncoded)&torrent_id=\(id)&file_id=\(file.id)&zip_link=false").string ?? ""
        guard link.hasPrefix("https://") || link.hasPrefix("http://") else { throw Failure.noLink }
        return link
    }
}
