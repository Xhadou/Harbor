import Foundation

/// lib/debrid/realdebrid.ts. It has no way to ask what is cached: only the viewer's own library tells.
struct RealDebrid: DebridService {
    let slug = DebridSlug.rd
    let key: String
    let http: HTTPClient
    let pause: DebridPause
    private static let base = "https://api.real-debrid.com/rest/1.0"

    private func headers(_ more: [String: String] = [:]) -> [String: String] {
        ["Authorization": "Bearer \(key)", "Accept": "application/json"].merging(more) { $1 }
    }

    private func read(_ r: HTTPRequest) async throws(DebridFailure) -> JSON {
        let a = try await DebridCall.send(http, r)
        if a.status == 401 || a.status == 403 { throw DebridFailure(DebridCall.saysUnpaid(a.json?["error"].text) ? "not-premium" : "unauthorized", status: a.status) }
        if let f = DebridCall.common(a.status) { throw f }
        if a.status == 509 { throw DebridFailure("traffic-limit", status: 509) }
        if a.status == 204 { return .null }
        guard a.ok else { throw DebridFailure(a.json?["error"].text ?? "http-\(a.status)", status: a.status) }
        guard let j = a.json else { throw DebridFailure("parse-error", status: a.status) }
        return j
    }

    private func get(_ path: String) async throws(DebridFailure) -> JSON { try await read(HTTPRequest("GET", Self.base + path, headers: headers())) }
    private func post(_ path: String, _ fields: [(String, String)]) async throws(DebridFailure) -> JSON {
        try await read(.form(Self.base + path, fields, headers: headers()))
    }

    /// Takes a torrent added only to be looked at off the account again, also when nobody waits for it any more.
    private func drop(_ id: String) async {
        let http = http, r = HTTPRequest("DELETE", Self.base + "/torrents/delete/\(id)", headers: headers())
        await Task.detached { _ = try? await http.send(r) }.value
    }

    func account() async throws -> DebridAccount {
        let u = try await get("/user")
        return DebridAccount(slug: slug, username: u["username"].text, email: u["email"].text, premium: (u["premium"].looseDouble ?? 0) > 0,
                             premiumUntil: DebridCall.seconds(u["expiration"].text))
    }

    func cached(_ hashes: [String]) async -> Set<String> { [] }

    private struct File { var id: Int; var path: String; var bytes: Double; var selected: Bool }

    private static func files(_ j: JSON) -> [File] {
        (j["files"].array ?? []).compactMap { f in
            f["id"].looseInt.map { File(id: $0, path: f["path"].text ?? "", bytes: f["bytes"].looseDouble ?? 0, selected: f["selected"].looseInt == 1) }
        }
    }

    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink {
        guard let id = try await post("/torrents/addMagnet", [("magnet", DebridCall.magnet(hash))])["id"].text else { throw DebridFailure("no-id") }
        do {
            let info = try await waitFor(id, fileIdx, episode)
            let links = (info["links"].array ?? []).compactMap(\.text)
            if links.isEmpty { throw DebridFailure("no-link") }
            let files = Self.files(info)
            guard let at = try Self.linkIndex(files, Self.wanted(files, fileIdx, episode), links.count) else { throw DebridFailure("exact-file-unavailable") }
            let u = try await post("/unrestrict/link", [("link", links[at])])
            guard let url = u["download"].text else { throw DebridFailure("no-link") }
            return DebridLink(url: url, filename: u["filename"].text, filesize: u["filesize"].looseDouble)
        } catch let f as DebridFailure where f == .aborted {
            await drop(id)
            throw f
        }
    }

    /// The torrent once it is here. What isn't held already is taken off the account again.
    private func waitFor(_ id: String, _ fileIdx: Int?, _ episode: EpisodeHint?) async throws -> JSON {
        var selected = false
        // A file the service holds is ready almost at once, so the first looks come soon; then they slow down.
        var wait = 120, waited = 0
        while waited < 10_800 {
            if Task.isCancelled { throw DebridFailure.aborted }
            let info = try await get("/torrents/info/\(id)"), status = info["status"].text ?? ""
            func give(_ code: String) async -> DebridFailure { await drop(id); return DebridFailure(code) }
            switch status {
            case "downloaded": return info
            case "magnet_error": throw await give("magnet-error")
            case "downloading", "queued": throw await give("not-cached")
            case "error", "virus", "dead": throw await give(status)
            case "magnet_conversion" where !selected, "waiting_files_selection" where !selected:
                let files = Self.files(info)
                let ids: [Int]
                do { ids = Self.choice(files, try Self.wanted(files, fileIdx, episode)) } catch { throw await give((error as? DebridFailure)?.code ?? "no-video-file") }
                if ids.isEmpty { throw await give("no-video-file") }
                _ = try await post("/torrents/selectFiles/\(id)", [("files", ids.map(String.init).joined(separator: ","))])
                selected = true
                wait = 120
            default: break
            }
            let step = min(wait, 10_800 - waited)
            try await pause(step)
            waited += step
            wait = min(600, wait * 2)
        }
        await drop(id)
        throw DebridFailure("timeout")
    }

    /// The file's place in the torrent: the episode's own, else as the addon said it.
    private static func wanted(_ files: [File], _ fileIdx: Int?, _ episode: EpisodeHint?) throws -> Int? {
        guard episode?.season != nil, episode?.episode != nil else { return fileIdx }
        let f = try DebridCall.pick(files, fileIdx, episode, name: \.path, size: \.bytes)
        return files.firstIndex { $0.id == f.id }
    }

    private static func choice(_ files: [File], _ at: Int?) -> [Int] {
        if let at, files.indices.contains(at) { return [files[at].id] }
        let films = files.filter { DebridCall.isFilm($0.path) }
        return (films.isEmpty ? files : films).map(\.id)
    }

    /// Links come one for each selected file, in order.
    private static func linkIndex(_ files: [File], _ at: Int?, _ links: Int) -> Int? {
        guard let at else { return 0 }
        guard files.indices.contains(at), let i = files.filter(\.selected).firstIndex(where: { $0.id == files[at].id }), i < links else { return nil }
        return i
    }

    func library() async throws -> [DebridEntry] {
        if let kept = await DebridLibraryCache.shared.get(slug, key) { return kept }
        var all: [JSON] = []
        for page in 1...5 {
            let list: [JSON]
            do { list = try await get("/torrents?limit=100&page=\(page)").array ?? [] } catch { if page == 1 { throw error }; break }
            all += list
            if list.count < 100 { break }
        }
        let out = all.filter { $0["status"].text == "downloaded" }.map {
            DebridEntry(slug: slug, id: $0["id"].text ?? "", hash: ($0["hash"].text ?? "").lowercased(), name: $0["filename"].text ?? "", size: $0["bytes"].looseDouble)
        }
        await DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
