import Foundation
@testable import HarborKit
import SwiftUI
import Testing
import UIKit
@testable import HarborPhone

/// Pictures that couldn't be had come once they can, and what isn't there is asked for once.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PicturesAgainTests {
    /// A host of pictures that answers `status`, and with a red one where that is 200. `answered`: how often it has chosen its answer.
    private func host(_ status: Locked<Int>, _ answered: Locked<Int> = Locked(0)) async throws -> Loopback {
        let red = try Data(contentsOf: #require(URL(string: Drawn.picture(.red))))
        return try await Loopback { _ in
            let s = status.withLock { $0 }
            answered.withLock { $0 += 1 }
            return s == 200 ? Loopback.Response(headers: ["Content-Type": "image/png"], body: red) : .text("", status: s)
        }
    }

    /// Not there by itself. Another test's picture may have had them all asked for meanwhile: then it may come.
    private func staysAway(_ drawn: Drawn) async -> Bool {
        let turn = PicturesAgain.shared.turn
        return await !drawn.shows { $0.red > 1000 } || PicturesAgain.shared.turn != turn
    }

    /// Asked a second and third time too: with everything else running, the first failure may still be on its way when it is asked.
    private func comesWhenAsked(_ drawn: Drawn) async -> Bool {
        for _ in 0..<3 {
            PicturesAgain.shared.ask()
            if await drawn.shows({ $0.red > 1000 }) { return true }
        }
        return false
    }

    @Test func onlyWhatIsNotThereIsRemembered() async throws {
        let status = Locked(503), web = try await host(status)
        let cache = ImageCache(folder: FileManager.default.temporaryDirectory.appending(path: "again-\(UUID().uuidString)", directoryHint: .isDirectory))
        for s in [503, 429, 403] {
            status.withLock { $0 = s }
            #expect(await cache.image(web.origin + "/a", pixels: 64) == nil && !cache.isLost(web.origin + "/a"))
        }
        // Nobody there at all.
        #expect(await cache.image("http://127.0.0.1:1/a", pixels: 64) == nil && !cache.isLost("http://127.0.0.1:1/a"))
        for s in [404, 410] {
            status.withLock { $0 = s }
            #expect(await cache.image(web.origin + "/gone\(s)", pixels: 64) == nil && cache.isLost(web.origin + "/gone\(s)"))
        }
        status.withLock { $0 = 200 }
        #expect(await cache.image(web.origin + "/a", pixels: 64) != nil)
    }

    @Test func aPictureComesOnceItCan() async throws {
        let status = Locked(503), answered = Locked(0), web = try await host(status, answered), url = web.origin + "/\(UUID().uuidString).png"
        let drawn = Drawn(Art(url: url, side: 200, without: "Film"), CGSize(width: 200, height: 100))
        try await until { answered.withLock { $0 } == 1 }
        status.withLock { $0 = 200 }
        #expect(await staysAway(drawn))
        #expect(await comesWhenAsked(drawn), "asked for \(web.requests.count) times")
        // It is there now: nothing more is asked.
        PicturesAgain.shared.ask()
        try await Task.sleep(for: .milliseconds(200))
        #expect(web.requests.count == 2)
    }

    @Test func aPictureThatIsNotThereIsAskedForOnce() async throws {
        let status = Locked(404), web = try await host(status)
        let drawn = Drawn(Art(url: web.origin + "/\(UUID().uuidString).png", side: 200, without: "Film"), CGSize(width: 200, height: 100))
        try await until { web.requests.count == 1 }
        try await Task.sleep(for: .milliseconds(300))
        for _ in 0..<2 { PicturesAgain.shared.ask(); try await Task.sleep(for: .milliseconds(150)) }
        #expect(web.requests.count == 1)
        withExtendedLifetime(drawn) {}
    }

    @Test func aNameInItsOwnLetteringComesOnceItCan() async throws {
        let status = Locked(503), answered = Locked(0), web = try await host(status, answered)
        let title = TitleRef(id: "tt1", type: "movie", name: "Film", logo: web.origin + "/\(UUID().uuidString).png")
        let drawn = Drawn(TitleMark(title, width: 270, height: 100, font: .title2), CGSize(width: 300, height: 120))
        try await until { answered.withLock { $0 } > 0 }
        status.withLock { $0 = 200 }
        #expect(await staysAway(drawn))
        #expect(await comesWhenAsked(drawn), "asked for \(web.requests.count) times")
    }

    /// On a line that is there they are asked for a few times and no more; without one its return is waited for.
    @Test func byItselfOnlyAFewTimes() async throws {
        var online = true
        let again = PicturesAgain(waits: [.milliseconds(20), .milliseconds(20)], online: { online })
        for turn in 1...2 {
            // Ten cards at once are one asking.
            for _ in 0..<10 { again.failed() }
            try await until { again.turn == turn }
        }
        again.failed()
        try await Task.sleep(for: .milliseconds(80))
        #expect(again.turn == 2)
        again.ask()
        #expect(again.turn == 3)
        online = false
        again.failed()
        try await Task.sleep(for: .milliseconds(80))
        #expect(again.turn == 3)
        online = true
        again.failed()
        try await until { again.turn == 4 }
    }
}

/// Collections, left for a series and come back to.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CollectionsKeptTests {
    /// As many pages of film series as asked for, two on each.
    private static let pages: @Sendable (String) -> String = { url in
        guard url.contains("search/collection"), let page = URLComponents(string: url)?.queryItems?.first(where: { $0.name == "page" })?.value.flatMap(Int.init) else { return "{}" }
        let found = (0..<20).map { #"{"id":\#(900_000 + page * 100 + $0),"name":"Set \#(page) \#($0) Collection","backdrop_path":"/x.jpg"}"# }
        return #"{"page":\#(page),"total_pages":50,"results":[\#(found.joined(separator: ","))]}"#
    }

    private func session(_ app: AppModel, _ http: Held) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Ada", color: "#fff", isPrimary: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: http)
    }

    @Test func whatWasBrokenOffGoesOn() async throws {
        let app = AppModel(), http = Held(Self.pages), list = SagaListModel(session(app, http).browsing.sagas(.all))
        list.more()
        try await until { await !http.asked.isEmpty }
        list.stop()
        #expect(list.loading)
        await http.letGo()
        try await Task.sleep(for: .milliseconds(100))
        #expect(list.found.isEmpty)
        list.resume()
        try await until { !list.loading }
        let n = list.found.count
        #expect(n > 0)
        // Through already, it stays as it is.
        list.stop(); list.resume()
        #expect(!list.loading && list.found.count == n)
        list.more()
        try await until { list.found.count > n }
    }

    @Test func thePageComesBackToTheSameList() async throws {
        let app = AppModel(), http = Held(open: true, Self.pages), s = session(app, http)
        app.active = Profile(syncId: "p", name: "Ada", color: "#fff", isPrimary: true)
        app.browse = s
        let drawn = Drawn(NavigationStack { CollectionsPage() }.environment(app), CGSize(width: 390, height: 800))
        func asked() async -> Int { await http.asked.filter { $0.contains("search/collection") }.count }
        try await until { await asked() > 0 }
        try await Task.sleep(for: .milliseconds(500))
        let n = await asked()
        for _ in 0..<2 {
            drawn.leaves()
            try await Task.sleep(for: .milliseconds(200))
            drawn.comes()
            try await Task.sleep(for: .milliseconds(500))
        }
        #expect(await asked() == n)
    }
}
