import Foundation
import HarborKit

/// Where a trailer plays from, and until when.
struct TrailerAddress: Equatable, Sendable {
    let id: String
    let url: URL
    let until: Date
}

/// Turns a trailer's id into an address the phone's own player takes. How that is done changes with where trailers are
/// kept, and nothing else of the app knows of it.
protocol TrailerSource: Sendable {
    /// Nil where the trailer is there for nobody here: taken down, or not shown in this country.
    func address(of id: String) async throws -> TrailerAddress?
}

/// YouTube, asked as its own player asks it: what comes back is one HLS address with every size of the picture, which the
/// system's player picks from by itself. Asked on the phone, as the Mac and the TV ask on theirs. Without cookies, an
/// account, or a word on who asks or with what: the number YouTube wants a caller to have is one it gave out itself,
/// kept for this run of the app alone.
actor YouTubeTrailers: TrailerSource {
    private struct Failed: Error {}
    private let http: URLSession
    private let base: String
    private let now: @Sendable () -> Date
    private var visitor: Task<String, any Error>?

    /// The caller with an HLS address for every film, and none of the puzzles meant for browsers.
    private static let version = "1.02"
    private static let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    private static let client: JSON.Object = [
        "clientName": "VISIONOS", "clientVersion": .string(version), "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
        "osName": "visionOS", "osVersion": "26.5.23O471", "hl": "en", "userAgent": .string(agent),
    ]

    init(base: String = "https://www.youtube.com", now: @escaping @Sendable () -> Date = { .now }) {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil; c.timeoutIntervalForRequest = 8
        http = URLSession.counted(c, as: .trailer); self.base = base; self.now = now
    }

    func address(of id: String) async throws -> TrailerAddress? {
        for _ in 0..<2 {
            let who = try await caller(), said = try await ask("player", ["videoId": .string(id), "contentCheckOk": true, "racyCheckOk": true], who)
            let status = said["playabilityStatus"]?["status"]?.string
            if status == "OK" {
                let stream = said["streamingData"]
                guard let url = stream?["hlsManifestUrl"]?.string.flatMap(URL.init) else { throw Failed() }
                let seconds = stream?["expiresInSeconds"]?.looseDouble ?? 3600
                return TrailerAddress(id: id, url: url, until: now().addingTimeInterval(max(30, seconds - 300)))
            }
            // Its number is no longer taken: once more with another.
            guard status == "LOGIN_REQUIRED" else { return nil }
            visitor = nil
        }
        // Refused, which says nothing of the trailer itself: another time it may be given.
        throw Failed()
    }

    private func caller() async throws -> String {
        if let visitor { return try await visitor.value }
        let task = Task {
            guard let v = try await ask("visitor_id", [:], nil)["responseContext"]?["visitorData"]?.string else { throw Failed() }
            return v
        }
        visitor = task
        do { return try await task.value } catch { visitor = nil; throw error }
    }

    private func ask(_ what: String, _ more: JSON.Object, _ visitor: String?) async throws -> JSON {
        guard let url = URL(string: "\(base)/youtubei/v1/\(what)?prettyPrint=false") else { throw Failed() }
        var client = Self.client, body = more, r = URLRequest(url: url)
        if let visitor { client["visitorData"] = .string(visitor); r.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        body["context"] = .object(["client": .object(client)])
        r.httpMethod = "POST"
        r.httpBody = JSON.object(body).data
        for (name, value) in ["Content-Type": "application/json", "User-Agent": Self.agent, "Accept-Language": "en", "X-YouTube-Client-Name": "101", "X-YouTube-Client-Version": Self.version] {
            r.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await http.data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failed() }
        return try JSON(parsing: String(decoding: data, as: UTF8.self))
    }
}

/// The addresses that are known: each is asked for once and kept until it runs out.
@MainActor
final class TrailerBook {
    static let shared = TrailerBook(YouTubeTrailers())
    private let source: any TrailerSource
    private let limit: Duration
    private let now: () -> Date
    private var known: [String: TrailerAddress] = [:]
    /// There for nobody here, and since when that is known.
    private var none: [String: Date] = [:]
    private var asking: [String: Task<TrailerAddress?, any Error>] = [:]

    init(_ source: any TrailerSource, limit: Duration = .seconds(8), now: @escaping () -> Date = { .now }) { self.source = source; self.limit = limit; self.now = now }

    /// The first of these that can be had, best first; nil when none can, or not in time.
    func address(_ ids: [String]) async -> TrailerAddress? {
        let (answers, say) = AsyncStream.makeStream(of: TrailerAddress?.self)
        let work = Task { say.yield(await first(of: ids)); say.finish() }
        let late = Task { [limit] in try? await Task.sleep(for: limit); say.finish() }
        defer { work.cancel(); late.cancel() }
        for await a in answers { return a }
        return nil
    }

    /// This one led to nothing: forgotten, and the trailers are asked for anew, itself first.
    func another(for bad: TrailerAddress, _ ids: [String]) async -> TrailerAddress? {
        if known[bad.id] == bad { known[bad.id] = nil }
        return await address(ids)
    }

    /// Addresses are given out for one connection: on another none of them is any good, and what wasn't shown there may be here.
    func moved() { known = [:]; none = [:] }

    private func first(of ids: [String]) async -> TrailerAddress? {
        for id in ids {
            guard !Task.isCancelled else { return nil }
            if let a = known[id], a.until > now() { return a }
            if let since = none[id], now().timeIntervalSince(since) < 3600 { continue }
            let task = asking[id] ?? Task { [source] in try await source.address(of: id) }
            asking[id] = task
            let got = await task.result
            asking[id] = nil
            switch got {
            case .success(let a?): known[id] = a; return a
            case .success(nil): none[id] = now()
            case .failure: break
            }
        }
        return nil
    }
}
