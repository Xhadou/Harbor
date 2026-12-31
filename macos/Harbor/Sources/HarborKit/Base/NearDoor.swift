import Foundation

/// Harbor's service has a second address near whoever asks (service/pages/forward.ts), which keeps what the service says to
/// everybody alike. Requests for that go there first, and to the service itself where the near address hasn't got it. Nothing
/// else does: accounts, sync, friends and whatever was typed stay between the app and the service.
struct NearDoor: Sendable {
    /// The app's one: what it learns of the near address holds for everybody.
    static let shared = NearDoor()

    var far = harborService
    var near = harborTitles
    var now: @Sendable () -> Int = nowMs
    private let restsUntil = Locked(Int.min)

    init(far: String = harborService, near: String = harborTitles, now: @escaping @Sendable () -> Int = nowMs) {
        self.far = far; self.near = near; self.now = now
    }

    /// What the near address passes on. `/titles/` has a way of its own (TitleService).
    private static let routes = [
        #"/rank/[a-z0-9-]{1,40}\.json"#,
        #"/api/imdb/(title|episodes|parental)/tt\d{1,10}"#,
        #"/api/tvdb/v4/search/remoteid/[A-Za-z0-9_]{1,20}"#,
        #"/api/tvdb/v4/series/\d{1,9}/extended(\?short=true)?"#,
        #"/api/tvdb/v4/(movies|seasons|lists)/\d{1,9}/extended"#,
        #"/api/tvdb/v4/series/\d{1,9}/episodes/[a-z]{2,20}(/[a-z]{2,3})?(\?page=\d{1,2})?"#,
        #"/api/tvdb/v4/seasons/\d{1,9}/translations/[a-z]{2,3}"#,
    ].joined(separator: "|")

    /// The same request at the near address; nil for one that has no business there.
    func request(for r: HTTPRequest) -> HTTPRequest? {
        guard r.method == "GET", r.body == nil, r.url.hasPrefix(far + "/"), r.headers.keys.allSatisfy({ $0.lowercased() == "accept" }) else { return nil }
        let path = r.url.dropFirst(far.count)
        guard path.range(of: "^(?:\(Self.routes))$", options: .regularExpression) != nil else { return nil }
        var out = r
        out.url = near + path
        // TheTVDB's own answers can take the service a while.
        out.patience = path.hasPrefix("/api/tvdb/") ? 6 : 3
        return out
    }

    func ask(_ r: HTTPRequest, _ send: (HTTPRequest) async throws -> HTTPResponse) async throws -> HTTPResponse {
        guard now() >= restsUntil.withLock({ $0 }), let first = request(for: r) else { return try await send(r) }
        do {
            // Whatever comes in JSON is the service's own word, and would be the same at its other address.
            let said = try await send(first)
            if said.isJSON { return said }
        } catch is CancellationError {
            throw CancellationError()
        } catch {}
        let said = try await send(r)
        if said.isJSON { restsUntil.withLock { $0 = now() + 10 * 60_000 } }
        return said
    }
}

private extension HTTPResponse {
    /// By how it begins: the near address says what it has to say itself in plain words.
    var isJSON: Bool { body.first { !" \n\r\t".utf8.contains($0) }.map { "{[".utf8.contains($0) } ?? false }
}
