import Foundation

/// lib/debrid/premiumize.ts. The key goes in the address, so no address of it may be logged.
struct Premiumize: DebridService {
    let slug = DebridSlug.pm
    let key: String
    let http: HTTPClient

    private func address(_ path: String) -> String { "https://www.premiumize.me/api\(path)\(path.contains("?") ? "&" : "?")apikey=\(key.queryEncoded)" }

    private func read(_ r: HTTPRequest) async throws(DebridFailure) -> JSON {
        let a = try await DebridCall.send(http, r)
        if a.status == 429, let f = DebridCall.common(429) { throw f }
        guard a.ok else { throw DebridFailure("http-\(a.status)", status: a.status) }
        guard let j = a.json else { throw DebridFailure("parse-error", status: a.status) }
        if j["status"].text == "error" {
            let why = (j["message"].text ?? "").lowercased()
            let code = why.contains("not_logged_in") || why.contains("invalid api") ? "unauthorized"
                : why.contains("not_premium") || why.contains("expired") ? "not-premium" : why.contains("rate") ? "rate-limited" : "pm-error"
            throw DebridFailure(code, status: a.status)
        }
        return j
    }

    private func get(_ path: String) async throws(DebridFailure) -> JSON { try await read(HTTPRequest("GET", address(path), headers: ["Accept": "application/json"])) }

    func account() async throws -> DebridAccount {
        let u = try await get("/account/info"), until = u["premium_until"].looseDouble
        return DebridAccount(slug: slug, username: u["customer_id"].text, email: nil, premium: until.map { $0 > Date().timeIntervalSince1970 } ?? false, premiumUntil: until.map { Int($0) })
    }

    func cached(_ hashes: [String]) async -> Set<String> {
        await DebridCall.inBatches(hashes, of: 100) { batch in
            let said = try await get("/cache/check?" + batch.map { "items%5B%5D=\($0.queryEncoded)" }.joined(separator: "&"))["response"].array ?? []
            return Set(zip(batch, said).filter { $1.bool == true }.map(\.0))
        }
    }

    private struct File { var path: String, size: Double, link: String?, stream: String? }

    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink {
        let r = try await read(.form(address("/transfer/directdl"), [("src", DebridCall.magnet(hash))], headers: ["Accept": "application/json"]))
        let files = (r["content"].array ?? []).map { f in
            File(path: f["path"].text ?? "", size: f["size"].looseDouble ?? 0, link: f["link"].content, stream: f["transcode_status"].text == "finished" ? f["stream_link"].content : nil)
        }
        if files.isEmpty { throw DebridFailure("not-cached") }
        let f = try DebridCall.pick(files, fileIdx, episode, name: \.path, size: \.size)
        guard let url = f.stream ?? f.link else { throw DebridFailure("no-link") }
        return DebridLink(url: url, filename: f.path.split(separator: "/").last.map(String.init), filesize: f.size)
    }

    func library() async throws -> [DebridEntry] {
        if let kept = await DebridLibraryCache.shared.get(slug, key) { return kept }
        let out = (try await get("/transfer/list")["transfers"].array ?? []).filter { ["finished", "seeding"].contains($0["status"].text ?? "") }.map {
            DebridEntry(slug: slug, id: $0["id"].text ?? "", hash: "", name: $0["name"].text ?? "")
        }
        await DebridLibraryCache.shared.set(slug, key, out)
        return out
    }
}
