import Foundation

/// lib/debrid/debridlink.ts.
struct DebridLinkService: DebridService {
    let slug = DebridSlug.dl
    let key: String
    let http: HTTPClient
    let pause: DebridPause
    private static let base = "https://debrid-link.com/api/v2"

    private var headers: [String: String] { ["Authorization": "Bearer \(key)", "Accept": "application/json"] }

    private func read(_ r: HTTPRequest) async throws(DebridFailure) -> JSON {
        let a = try await DebridCall.send(http, r)
        let why = a.json?["error"].text ?? a.json?["message"].text
        if a.status == 401 || a.status == 403 { throw DebridFailure(DebridCall.saysUnpaid(why) ? "not-premium" : "unauthorized", status: a.status) }
        if let f = DebridCall.common(a.status) { throw f }
        if a.status == 204 { return .null }
        guard a.ok else { throw DebridFailure(DebridCall.saysUnpaid(why) ? "not-premium" : a.json?["error"].text ?? "http-\(a.status)", status: a.status) }
        guard let j = a.json else { throw DebridFailure("parse-error", status: a.status) }
        return j["value"] ?? .null
    }

    private func get(_ path: String) async throws(DebridFailure) -> JSON { try await read(HTTPRequest("GET", Self.base + path, headers: headers)) }

    func account() async throws -> DebridAccount {
        let u = try await get("/account/infos"), left = u["premiumLeft"].looseInt
        return DebridAccount(slug: slug, username: u["username"].text, email: u["email"].text, premium: (u["accountType"].looseInt ?? 0) > 0 || (left ?? 0) > 0,
                             premiumUntil: left.map { Int(Date().timeIntervalSince1970) + $0 })
    }

    func cached(_ hashes: [String]) async -> Set<String> {
        await DebridCall.inBatches(hashes, of: 20) { batch in
            let o = try await get("/seedbox/cached?url=\(batch.joined(separator: ",").queryEncoded)").object
            return Set(batch.filter { o?[$0]?.object != nil || o?[$0]?.array != nil })
        }
    }

    private struct File { var id: String, name: String, size: Double, link: String? }
    private struct Box {
        var id: String, ready: Bool, failed: Bool, files: [File], json: JSON
        init?(_ j: JSON) {
            guard let id = j["id"].text else { return nil }
            self.id = id; json = j
            ready = j["status"].looseInt == 6 || j["downloadPercent"].looseDouble == 100
            failed = j["status"].looseInt == 100
            files = (j["files"].array ?? []).map { File(id: $0["id"].text ?? "", name: $0["name"].text ?? "", size: $0["size"].looseDouble ?? 0, link: $0["downloadUrl"].content) }
        }
    }

    /// Takes a torrent that isn't held already off the account again, also when nobody waits for it any more.
    private func drop(_ id: String) async {
        let http = http, r = HTTPRequest("DELETE", Self.base + "/seedbox/\(id)/remove", headers: headers)
        await Task.detached { _ = try? await http.send(r) }.value
    }

    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink {
        let made = try await read(.form(Self.base + "/seedbox/add", [("url", DebridCall.magnet(hash)), ("async", "true")], headers: headers))
        guard let id = made["id"].text else { throw DebridFailure("no-id") }
        do {
            for _ in 0..<24 {
                if Task.isCancelled { throw DebridFailure.aborted }
                let found = try await get("/seedbox/list?ids=\(id.queryEncoded)")
                if let box = Box(found[0] ?? found) {
                    if box.ready {
                        let f = try DebridCall.pick(box.files, fileIdx, episode, name: \.name, size: \.size)
                        guard let url = f.link else { throw DebridFailure("no-link") }
                        return DebridLink(url: url, filename: f.name, filesize: f.size)
                    }
                    if box.failed { await drop(id); throw DebridFailure("error") }
                }
                try await pause(800)
            }
        } catch let f as DebridFailure where f == .aborted {
            await drop(id)
            throw f
        }
        await drop(id)
        throw DebridFailure("not-cached")
    }

    func library() async throws -> [DebridEntry] {
        if let kept = await DebridLibraryCache.shared.get(slug, key) { return kept }
        var all: [Box] = []
        for page in 0..<5 {
            guard let list = try? await get("/seedbox/list?perPage=50&page=\(page)").array else { break }
            all += list.compactMap(Box.init)
            if list.count < 50 { break }
        }
        let out = all.filter(\.ready).map { b in
            DebridEntry(slug: slug, id: b.id, hash: (b.json["hashString"].text ?? "").lowercased(), name: b.json["name"].text ?? "", size: b.json["totalSize"].looseDouble,
                        files: b.files.map { .init(id: $0.id, name: $0.name, size: $0.size) })
        }.filter { !$0.hash.isEmpty }
        await DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
