import Foundation

/// lib/debrid/alldebrid.ts. Errors come inside a 200, by name.
struct AllDebrid: DebridService {
    let slug = DebridSlug.ad
    let key: String
    let http: HTTPClient
    let pause: DebridPause
    private static let ready = 4

    private func address(_ path: String) -> String { "https://api.alldebrid.com/v4\(path)\(path.contains("?") ? "&" : "?")agent=Harbor" }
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

    private static func files(_ j: JSON) -> [File] {
        (j["links"].array ?? []).compactMap { l in l["link"].text.map { File(link: $0, name: l["filename"].text ?? "", size: l["size"].looseDouble ?? 0) } }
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
            let found = try await get("/magnet/status?id=\(id)")["magnets"] ?? .null
            // One or a list, by the account's age; never another torrent's.
            if let m = (found.array ?? [found]).first(where: { $0["id"].text == id }) {
                let code = m["statusCode"].looseInt ?? 0
                if code == Self.ready { return try DebridCall.pick(Self.files(m), fileIdx, episode, name: \.name, size: \.size) }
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
        let out = (try await get("/magnet/status")["magnets"].array ?? []).filter { $0["statusCode"].looseInt == Self.ready }.map { m in
            DebridEntry(slug: slug, id: m["id"].text ?? "", hash: (m["hash"].text ?? "").lowercased(), name: m["filename"].text ?? m["filename_original"].text ?? "",
                        size: m["size"].looseDouble, files: Self.files(m).map { .init(id: $0.link, name: $0.name, size: $0.size) })
        }
        await DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
