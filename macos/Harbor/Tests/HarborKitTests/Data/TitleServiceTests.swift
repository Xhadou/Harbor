import Foundation
@testable import HarborKit
import Testing

/// Harbor's own service first, Cinemeta where it doesn't know or doesn't answer.
struct TitleServiceTests {
    /// Answers for the service ("own") and for Cinemeta, and what was asked.
    private final class Both: HTTPClient {
        let asked = Locked<[String]>([]), own: @Sendable (String) async throws -> HTTPResponse, theirs: @Sendable (String) throws -> HTTPResponse
        init(own: @escaping @Sendable (String) async throws -> HTTPResponse, theirs: @escaping @Sendable (String) throws -> HTTPResponse = { _ in HTTPResponse(200, #"{"meta":{"name":"theirs"},"metas":[{"id":"tt2"}]}"#) }) { self.own = own; self.theirs = theirs }
        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            let mine = r.url.hasPrefix("https://own.example/titles/"), path = String(r.url.dropFirst(mine ? 27 : Stremio.cinemeta.count + 1))
            asked.withLock { $0.append((mine ? "own " : "cinemeta ") + path) }
            return try await mine ? own(path) : theirs(path)
        }
    }

    private func service(_ clock: @escaping @Sendable () -> Int = { 1 }, seconds: Double = 5) -> TitleService { TitleService(base: "https://own.example", near: nil, seconds: seconds, clock: clock) }
    private let film = "meta/movie/tt1234567.json", top = "catalog/movie/top.json"

    @Test func itsOwnAnswerIsEnough() async throws {
        let http = Both { _ in HTTPResponse(200, #"{"meta":{"name":"own"}}"#) }
        #expect(try await service().ask(film, http)["meta"]?["name"]?.string == "own")
        #expect(http.asked.withLock { $0 } == ["own \(film)"])
    }

    @Test func whatItDoesntKnowCinemetaIsAsked() async throws {
        let s = service(), http = Both { $0.hasPrefix("meta") ? HTTPResponse(200, #"{"meta":null}"#) : HTTPResponse(200, #"{"metas":[]}"#) }
        for path in [film, top, "catalog/series/top/search=x%20y.json"] {
            let o = try await s.ask(path, http)
            #expect(o["meta"]?["name"]?.string == "theirs")
        }
        // Not knowing is no failure: it was asked each time.
        #expect(http.asked.withLock { $0 }.count { $0.hasPrefix("own") } == 3)
        // An empty later page is the end.
        #expect(try await s.ask("catalog/movie/top/skip=300.json", http).array("metas")?.isEmpty == true)
    }

    @Test func afterAFailureItIsLeftAloneForTenMinutes() async throws {
        let now = Locked(1000), http = Both { _ in HTTPResponse(503, "{}") }, s = service { now.withLock { $0 } }
        _ = try await s.ask(film, http)
        _ = try await s.ask(top, http)
        #expect(http.asked.withLock { $0 } == ["own \(film)", "cinemeta \(film)", "cinemeta \(top)"])
        now.withLock { $0 += TitleService.rest }
        _ = try await s.ask(top, http)
        #expect(http.asked.withLock { $0 }.suffix(2) == ["own \(top)", "cinemeta \(top)"])
    }

    @Test func aSlowOneIsNotWaitedFor() async throws {
        let http = Both { _ in try await Task.sleep(for: .seconds(30)); throw Unreachable() }, began = ContinuousClock.now
        #expect(try await service(seconds: 0.05).ask(film, http)["meta"]?["name"]?.string == "theirs")
        #expect(ContinuousClock.now - began < .seconds(10))
    }

    @Test func withoutAConnectionTheServiceIsntBlamed() async throws {
        let up = Locked(false), http = Both(own: { _ in guard up.withLock({ $0 }) else { throw Unreachable() }; return HTTPResponse(200, #"{"meta":{"name":"own"}}"#) }, theirs: { _ in throw Unreachable() }), s = service()
        await #expect(throws: Unreachable.self) { try await s.ask(film, http) }
        up.withLock { $0 = true }
        #expect(try await s.ask(film, http)["meta"]?["name"]?.string == "own")
    }

    @Test func scoresAskCinemetaFirst() async throws {
        let fine = Both { _ in HTTPResponse(200, #"{"meta":{"name":"own"}}"#) }
        #expect(try await service().ask(film, fine, first: .cinemeta)["meta"]?["name"]?.string == "theirs")
        #expect(fine.asked.withLock { $0 } == ["cinemeta \(film)"])
        let down = Both(own: { _ in HTTPResponse(200, #"{"meta":{"name":"own"}}"#) }, theirs: { _ in HTTPResponse(500, "") })
        #expect(try await service().ask(film, down, first: .cinemeta)["meta"]?["name"]?.string == "own")
    }

    @Test func onlyWhatItHasIsAskedOfIt() {
        #expect(TitleService.knows(film) && TitleService.knows("catalog/series/top/genre=Sci-Fi&skip=100.json"))
        for path in ["meta/movie/tmdb:movie:5.json", "meta/series/kitsu:1.json", "meta/movie/tt12.json", "catalog/movie/year.json", "catalog/anime/top.json"] { #expect(!TitleService.knows(path)) }
    }

    @Test func aPictureMetahubLacks() {
        #expect(service().art(for: "https://images.metahub.space/poster/small/tt1234567/img") == "https://own.example/titles/art/poster/tt1234567")
        #expect(service().art(for: "https://images.metahub.space/logo/medium/tt1234567/img") == "https://own.example/titles/art/logo/tt1234567")
        for url in ["https://image.tmdb.org/t/p/w500/x.jpg", "https://images.metahub.space/poster/small/kitsu:1/img", "https://episodes.metahub.space/tt1234567/1/1/w300.jpg"] { #expect(service().art(for: url) == nil) }
    }

    // MARK: The door nearby

    /// Which of the two doors were asked, and Cinemeta.
    private final class Doors: HTTPClient {
        let asked = Locked<[String]>([]), near: Locked<HTTPResponse?>, own: Locked<HTTPResponse?>
        init(near: HTTPResponse?, own: HTTPResponse? = HTTPResponse(200, #"{"meta":{"name":"own"}}"#)) { self.near = Locked(near); self.own = Locked(own) }
        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            let who = r.url.hasPrefix("https://near.example/titles/") ? "near" : r.url.hasPrefix("https://own.example/titles/") ? "own" : "cinemeta"
            asked.withLock { $0.append(who) }
            if who == "cinemeta" { return HTTPResponse(200, #"{"meta":{"name":"theirs"}}"#) }
            let door = who == "near" ? near : own
            guard let answer = door.withLock({ $0 }) else { throw Unreachable() }
            return answer
        }
        func took() -> [String] { asked.withLock { let a = $0; $0 = []; return a } }
    }

    private func doored(_ clock: @escaping @Sendable () -> Int = { 1 }) -> TitleService { TitleService(base: "https://own.example", near: "https://near.example", clock: clock) }

    @Test func theNearDoorIsEnough() async throws {
        let http = Doors(near: HTTPResponse(200, #"{"meta":{"name":"near"}}"#)), s = doored()
        #expect(try await s.ask(film, http)["meta"]?["name"]?.string == "near")
        #expect(http.took() == ["near"])
        #expect(s.art(for: "https://images.metahub.space/poster/small/tt1234567/img") == "https://near.example/titles/art/poster/tt1234567")
    }

    @Test(arguments: [nil, HTTPResponse(503, "The service can't be reached"), HTTPResponse(200, "<html>")])
    func aShutNearDoorIsPassedByForTenMinutes(_ shut: HTTPResponse?) async throws {
        let now = Locked(1000), http = Doors(near: shut), s = doored { now.withLock { $0 } }
        #expect(try await s.ask(film, http)["meta"]?["name"]?.string == "own")
        #expect(http.took() == ["near", "own"])
        #expect(s.art(for: "https://images.metahub.space/poster/small/tt1234567/img") == "https://own.example/titles/art/poster/tt1234567")
        _ = try await s.ask(film, http)
        #expect(http.took() == ["own"])
        now.withLock { $0 += TitleService.rest }
        _ = try await s.ask(film, http)
        #expect(http.took() == ["near", "own"])
    }

    @Test func theServicesOwnWordIsntAskedForTwice() async throws {
        let http = Doors(near: HTTPResponse(502, #"{"error":"titles_unavailable"}"#)), s = doored()
        #expect(try await s.ask(film, http)["meta"]?["name"]?.string == "theirs")
        #expect(http.took() == ["near", "cinemeta"])
        http.near.withLock { $0 = HTTPResponse(200, #"{"meta":null}"#) }
        #expect(try await doored().ask(film, http)["meta"]?["name"]?.string == "theirs")
        #expect(http.took() == ["near", "cinemeta"])
    }

    @Test func withBothDoorsShutTheNearOneIsntBlamed() async throws {
        let http = Doors(near: nil, own: nil), now = Locked(1000), s = doored { now.withLock { $0 } }
        _ = try await s.ask(film, http)
        #expect(http.took() == ["near", "own", "cinemeta"])
        now.withLock { $0 += TitleService.rest }
        _ = try await s.ask(film, http)
        #expect(http.took() == ["near", "own", "cinemeta"])
    }

    @Test func aTestsServiceHasNoNearDoor() {
        #expect(HarborEnvironment.titlesURL([:]) == harborTitles)
        #expect(HarborEnvironment.titlesURL(["HARBOR_SERVICE_URL": "http://127.0.0.1:1"]) == nil)
        #expect(HarborEnvironment.titlesURL(["HARBOR_SERVICE_URL": "http://127.0.0.1:1", "HARBOR_TITLES_URL": "http://127.0.0.1:2"]) == "http://127.0.0.1:2")
    }
}
