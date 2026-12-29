import Foundation
import HarborKit
import Testing
@testable import HarborPhone

/// GitHub's list of releases, as it was put in its place.
private final class Releases: HTTPClient {
    let asked = Locked<[HTTPRequest]>([])
    let answer: HTTPResponse?
    init(_ answer: HTTPResponse?) { self.answer = answer }

    func send(_ r: HTTPRequest) async throws -> HTTPResponse {
        asked.withLock { $0.append(r) }
        guard let answer else { throw URLError(.notConnectedToInternet) }
        return answer
    }
}

@MainActor
struct UpdateNoticeTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0

    private func release(_ tag: String, _ file: String = "Harbor-iPhone.ipa", _ more: String = "") -> String {
        #"{"tag_name":"\#(tag)","draft":false,"prerelease":false,"assets":[{"name":"\#(file)"}]\#(more)}"#
    }
    private func list(_ all: String...) -> Releases { Releases(HTTPResponse(200, "[\(all.joined(separator: ","))]")) }
    private func notice(_ site: Releases, _ store: MemoryStore = MemoryStore(), version: String = "1.0.0") -> UpdateNotice { UpdateNotice(store: store, http: site, version: version) }

    @Test func theNewestForThePhoneIsNamed() async {
        let n = notice(list(release("ios-v1.2.0"), release("ios-v1.10.0"), release("ios-v1.0.0"), release("v1.0.55", "Harbor.dmg"), release("tv-v2.0.0", "Harbor-TV.apk")))
        #expect(n.newer == nil)
        await n.look(now: start)
        #expect(n.newer == "1.10.0")
        #expect(UpdateNotice.page("1.10.0") == "https://github.com/Xhadou/Harbor/releases/tag/ios-v1.10.0")
    }

    @Test func whatIsntAFinishedReleaseForThePhoneIsPassedOver() async {
        let site = list(release("v9.0.0"), release("tv-v9.0.0"), release("ios-v9"), release("xios-v9.0.0"), release("ios-v9.0.0-beta"), release("ios-v9.0.0", "source.tar"),
                        #"{"tag_name":"ios-v9.0.1","draft":true,"assets":[{"name":"a.ipa"}]}"#, #"{"tag_name":"ios-v9.0.2","prerelease":true,"assets":[{"name":"a.ipa"}]}"#, #"{"tag_name":"ios-v9.0.3"}"#,
                        release("ios-v1.0.0"), release("ios-v0.9.0"), "7", "null")
        let n = notice(site)
        await n.look(now: start)
        #expect(n.newer == nil && site.asked.withLock { $0.count } == 1)
    }

    /// Once a day, whether there was an answer or not; what is known is still said, also after a new start.
    @Test func itAsksOnceADay() async {
        let store = MemoryStore(), site = list(release("ios-v1.1.0")), n = notice(site, store)
        for hours in [0, 1, 23.9] { await n.look(now: start + hours * 3600) }
        #expect(site.asked.withLock { $0.count } == 1)
        let again = notice(site, store)
        #expect(again.newer == "1.1.0")
        await again.look(now: start + day - 1)
        #expect(site.asked.withLock { $0.count } == 1)
        await again.look(now: start + day)
        #expect(site.asked.withLock { $0.count } == 2 && again.newer == "1.1.0")
    }

    @Test(arguments: [nil, HTTPResponse(403, #"{"message":"rate limit"}"#), HTTPResponse(200, "<html>"), HTTPResponse(200, "{}")]) func noAnswerIsNoNews(_ answer: HTTPResponse?) async {
        let store = MemoryStore()
        await notice(list(release("ios-v1.1.0")), store).look(now: start)
        let site = Releases(answer), n = notice(site, store)
        for hours in [24.0, 25, 40] { await n.look(now: start + hours * 3600) }
        #expect(site.asked.withLock { $0.count } == 1 && n.newer == "1.1.0")
    }

    @Test func theLineGoesOnceItIsPutOn() async {
        let store = MemoryStore()
        await notice(list(release("ios-v1.1.0")), store).look(now: start)
        #expect(notice(list(), store, version: "1.1.0").newer == nil)
        #expect(notice(list(), store, version: "1.0.9").newer == "1.1.0")
    }

    /// A release that was taken back is no longer offered.
    @Test func aReleaseTakenBackIsForgotten() async {
        let store = MemoryStore()
        await notice(list(release("ios-v1.1.0")), store).look(now: start)
        let n = notice(list(release("ios-v1.0.0")), store)
        await n.look(now: start + day)
        #expect(n.newer == nil && notice(list(), store).newer == nil)
    }

    @Test func aClockSetBackDoesntStopIt() async {
        let store = MemoryStore(), site = list(release("ios-v1.1.0"))
        await notice(site, store).look(now: start + 400 * day)
        await notice(site, store).look(now: start)
        #expect(site.asked.withLock { $0.count } == 2)
    }

    @Test func theQuestionSaysNothingOfAnyone() async throws {
        let site = list()
        await notice(site, MemoryStore(["harborUser": "sam", "harborUserId": "acct-1"])).look(now: start)
        let r = try #require(site.asked.withLock { $0.first })
        #expect(r.method == "GET" && r.url == UpdateNotice.list && r.body == nil && r.headers == ["Accept": "application/vnd.github+json"])
    }
}
