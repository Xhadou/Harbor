import Foundation

/// lib/debrid/alldebrid.ts. Errors come inside a 200, by name.
struct AllDebrid: DebridService {
    let slug = DebridSlug.ad
    let key: String
    let http: HTTPClient
    let pause: DebridPause
    private static let ready = 4

    private func address(_ path: String, _ version: String = "v4") -> String { "https://api.alldebrid.com/\(version)\(path)\(path.contains("?") ? "&" : "?")agent=Harbor" }
    private var headers: [String: String] { ["Authorization": "Bearer \(key)", "Accept": "application/json"] }

    private func read(_ r: HTTPRequest) async throws(DebridFailure) -> JSON {
        let a = try await DebridCall.send(http, r)
        if a.status == 429, let f = DebridCall.common(429) { throw f }
        guard a.ok else { throw DebridFailure("http-\(a.status)", status: a.status) }
        guard let j = a.json else { throw DebridFailure("parse-error", status: a.status) }
        guard j["status"].text == "success" else { throw DebridFailure(j["error"]?["code"].text ?? "ad-error", status: a.status) }
        return j["data"] ?? .null
    }

    private func get(_ path: String) async throws(DebridFailure) -> JSON { try await read(HTTPRequest("GET", address(path), headers: headers)) }
    private func post(_ path: String, _ magnets: [String]) async throws(DebridFailure) -> JSON {
        try await read(.form(address(path), magnets.map { ("magnets[]", $0) }, headers: headers))
    }

    /// How the account's torrents stand, or one of them. One or a list, by the account's age.
    private func status(_ id: String? = nil) async throws(DebridFailure) -> [JSON] {
        let found = try await read(.form(address("/magnet/status", "v4.1"), id.map { [("id", $0)] } ?? [], headers: headers))["magnets"] ?? .null
        return found.array ?? [found]
    }

    func account() async throws -> DebridAccount {
        let u = try await get("/user")["user"] ?? .null
        return DebridAccount(slug: slug, username: u["username"].text, email: u["email"].text, premium: u["isPremium"].looseBool == true, premiumUntil: u["premiumUntil"].looseInt)
    }

    func cached(_ hashes: [String]) async -> Set<String> {
        await DebridCall.inBatches(hashes, of: 100) { batch in
            Set((try await post("/magnet/instant", batch)["magnets"].array ?? []).compactMap { $0["instant"].looseBool == true ? $0["hash"].text?.lowercased() : nil })
        }
    }

    private struct File { var link: String, name: String, size: Double }

    /// The files of a torrent's folders (`n` name, `s` size, `l` link, `e` what a folder holds), in their order.
    private static func files(_ tree: JSON?) -> [File] {
        (tree.array ?? []).flatMap { f in
            f["e"].array != nil ? files(f["e"]) : f["l"].text.map { [File(link: $0, name: f["n"].text ?? "", size: f["s"].looseDouble ?? 0)] } ?? []
        }
    }

    /// What each of these torrents holds, by its id: the list of all of them doesn't say.
    private func files(of ids: [String]) async throws(DebridFailure) -> [String: [File]] {
        var out: [String: [File]] = [:]
        for some in DebridCall.batches(ids, of: 100) {
            for m in try await read(.form(address("/magnet/files"), some.map { ("id[]", $0) }, headers: headers))["magnets"].array ?? [] {
                if let why = m["error"].object, ids.count == 1 { throw DebridFailure(why.text("code") ?? "magnet-error") }
                if let id = m["id"].text { out[id] = Self.files(m["files"]) }
            }
        }
        return out
    }

    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink {
        guard let made = try await post("/magnet/upload", [DebridCall.magnet(hash)])["magnets"]?[0] else { throw DebridFailure("no-result") }
        if let why = made["error"].object { throw DebridFailure(why.text("code") ?? "magnet-error") }
        guard let id = made["id"].text else { throw DebridFailure("no-result") }
        let file = try await waitFor(id, fileIdx, episode)
        let u = try await get("/link/unlock?link=\(file.link.queryEncoded)")
        if let later = u["delayed"].looseInt, later > 0 { return try await delayed(later) }
        return try Self.link(u)
    }

    private static func link(_ u: JSON) throws -> DebridLink {
        guard let url = u["link"].text else { throw DebridFailure("no-link") }
        return DebridLink(url: url, filename: u["filename"].text, filesize: u["filesize"].looseDouble)
    }

    private func waitFor(_ id: String, _ fileIdx: Int?, _ episode: EpisodeHint?) async throws -> File {
        for attempt in 0..<12 {
            if Task.isCancelled { throw DebridFailure.aborted }
            // Never another torrent's.
            if let m = try await status(id).first(where: { $0["id"].text == id }) {
                let code = m["statusCode"].looseInt ?? 0
                if code == Self.ready {
                    let files = if m["files"].array != nil { Self.files(m["files"]) } else { try await files(of: [id])[id] ?? [] }
                    return try DebridCall.pick(files, fileIdx, episode, name: \.name, size: \.size)
                }
                if (5...15).contains(code) { throw DebridFailure("status-\(code)") }
                if attempt >= 3 { throw DebridFailure("not-cached") }
            }
            try await pause(1500)
        }
        throw DebridFailure("no-link")
    }

    private func delayed(_ id: Int) async throws -> DebridLink {
        for _ in 0..<18 {
            try await pause(2500)
            let r = try await get("/link/delayed?id=\(id)")
            if r["status"].looseInt == 2 { return try Self.link(r) }
            if r["status"].looseInt == 3 { throw DebridFailure("delayed-error") }
        }
        throw DebridFailure("timeout")
    }

    func library() async throws -> [DebridEntry] {
        if let kept = await DebridLibraryCache.shared.get(slug, key) { return kept }
        let ready = try await status().filter { $0["statusCode"].looseInt == Self.ready }, held = try await files(of: ready.compactMap { $0["id"].text })
        let out = ready.map { m in
            let id = m["id"].text ?? ""
            return DebridEntry(slug: slug, id: id, hash: (m["hash"].text ?? "").lowercased(), name: m["filename"].text ?? m["filename_original"].text ?? "",
                               size: m["size"].looseDouble, files: (held[id] ?? []).map { .init(id: $0.link, name: $0.name, size: $0.size) })
        }
        await DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
