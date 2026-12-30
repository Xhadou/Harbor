import Foundation

/// Films and shows as Harbor itself asks for them: at Harbor's own service, and at Cinemeta when that doesn't
/// know or doesn't answer. Both speak the same format. What an installed Cinemeta addon lists isn't asked here.
/// The service has two doors: one near whoever asks, and its own address for when that one is shut.
public final class TitleService: Sendable {
    public static let shared = TitleService()

    enum First { case harbor, cinemeta }

    private let base: String
    private let near: String?
    private let seconds: Double
    private let clock: @Sendable () -> Int
    /// Until when the service is left alone, after it failed.
    private let rests = Locked(0)
    /// The same for the near door, once the other has answered in its place.
    private let nearRests = Locked(0)
    static let rest = 600_000

    init(base: String = HarborEnvironment.serviceURL(), near: String? = HarborEnvironment.titlesURL(), seconds: Double = 5, clock: @escaping @Sendable () -> Int = { nowMs() }) {
        self.base = base + "/titles"; self.near = near.map { $0 + "/titles" }; self.seconds = seconds; self.clock = clock
    }

    private enum Heard { case answer(JSON.Object), nothing, failed }

    private var nearDoor: String? { nearRests.withLock { $0 <= clock() } ? near : nil }

    /// The answer to "meta/movie/tt….json" or "catalog/series/top/….json".
    func ask(_ path: String, _ http: HTTPClient, first: First = .harbor) async throws -> JSON.Object {
        let theirs = "\(Stremio.cinemeta)/\(path)"
        guard Self.knows(path), rests.withLock({ $0 <= clock() }) else { return try await http.getObject(theirs) }
        if first == .cinemeta {
            do { return try await http.getObject(theirs) } catch let e where !(e is CancellationError) {
                if case .answer(let o) = await hear(path, http) { return o }
                throw e
            }
        }
        let heard = await hear(path, http)
        if case .answer(let o) = heard { return o }
        try Task.checkCancellation()
        let o = try await http.getObject(theirs)
        // With Cinemeta silent too it is this device's connection, and says nothing of the service.
        if case .failed = heard { rests.withLock { $0 = clock() + Self.rest } }
        return o
    }

    private func hear(_ path: String, _ http: HTTPClient) async -> Heard {
        guard let near = nearDoor else { return read(path, await say(base, path, http, within: seconds)) }
        // Whatever comes in JSON is the service's own word, and would be the same at its other door.
        if let r = await say(near, path, http, within: seconds * 0.6), r.json?.object != nil { return read(path, r) }
        let heard = read(path, await say(base, path, http, within: seconds))
        if case .failed = heard {} else { nearRests.withLock { $0 = clock() + Self.rest } }
        return heard
    }

    private func say(_ door: String, _ path: String, _ http: HTTPClient, within seconds: Double) async -> HTTPResponse? {
        let url = "\(door)/\(path)"
        return await OnlineSubtitles.within(seconds, { try? await http.send(HTTPRequest("GET", url)) })
    }

    private func read(_ path: String, _ r: HTTPResponse?) -> Heard {
        guard let r, r.status == 200, let o = r.json?.object else { return .failed }
        if path.hasPrefix("meta/") { return o.object("meta") == nil ? .nothing : .answer(o) }
        // An empty later page is the end of the list; an empty list is no list.
        return o.array("metas")?.isEmpty == false || path.contains("skip=") ? .answer(o) : .nothing
    }

    /// It has films and shows by their IMDb id, and the one list "top".
    static func knows(_ path: String) -> Bool {
        path.wholeMatch(of: /meta\/(?:movie|series)\/tt\d{5,10}\.json/) != nil || path.wholeMatch(of: /catalog\/(?:movie|series)\/top(?:\/.+)?\.json/) != nil
    }

    /// Where a picture that metahub doesn't give is asked for once more; nil for any other address.
    public func art(for url: String) -> String? {
        guard let m = url.wholeMatch(of: /https:\/\/images\.metahub\.space\/(poster|background|logo)\/[a-z]+\/(tt\d{5,10})\/img/) else { return nil }
        return "\(nearDoor ?? base)/art/\(m.1)/\(m.2)"
    }
}

extension HTTPClient {
    /// A title's own document, whole; nil when nobody has it.
    func title(_ type: String, _ id: String, first: TitleService.First = .harbor) async throws -> JSON? {
        try await titleService.ask("meta/\(type)/\(id.queryEncoded).json", self, first: first)["meta"]
    }

    /// One page of a list: "top", with what `Stremio.catalogPath` adds to it.
    func titles(_ type: String, _ list: String) async throws -> [Meta] {
        (try await titleService.ask("catalog/\(type)/\(list).json", self).array("metas") ?? []).compactMap(Meta.init(json:))
    }

    func titles(_ type: String, named words: String) async throws -> [Meta] { try await titles(type, "top/search=" + words.queryEncoded) }
}

extension AddonClient {
    /// What Harbor itself knows of a title, whichever addons there are.
    public func title(_ type: String, _ id: String) async throws -> Meta? { try await http.title(type, id).flatMap(Meta.init(json:)) }
    /// Harbor's own list of what is popular, or what a search in it finds ("top/search=…").
    public func titles(_ type: String, _ list: String) async throws -> [Meta] { try await http.titles(type, list) }
}
