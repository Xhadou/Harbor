import Foundation
import Testing
@testable import HarborKit

@Suite struct UpdateChannelTests {
    private struct Site: HTTPClient {
        var pages: [String: (Int, String)]
        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            let (status, text) = pages[r.url] ?? (404, "")
            return HTTPResponse(status: status, body: Data(text.utf8))
        }
    }

    private static func feed(_ v: String) -> String { #"{"version":"\#(v)","notes":"- one","platforms":{"darwin-aarch64-app":{"url":"https://x/\#(v).tar.gz","signature":"S"}}}"# }
    /// Every release here holds this edition but the last, which is from before there were two.
    private static let list: String = {
        let has = #""assets":[{"name":"latest-swift.json"}]"#
        return """
        [{"tag_name":"tv-v0.10.9","published_at":"2026-12-22T00:00:00Z",\(has)},{"tag_name":"v1.0.54","prerelease":true,"published_at":"2026-12-23T00:00:00Z",\(has)},
         {"tag_name":"v1.0.55","draft":true,\(has)},{"tag_name":"v1.0.52","body":"- old","published_at":"2026-12-20T00:00:00Z",\(has)},{"tag_name":"v1.0.53",\(has)},
         {"tag_name":"v1.0.51",\(has)},{"tag_name":"v1.0.50","assets":[{"name":"latest.json"}]}]
        """
    }()
    private let updates = UpdateFeed(
        UpdateSource(feed: URL(string: "https://f/latest.json")!, key: "k", list: URL(string: "https://f/list")!, downloads: URL(string: "https://f/get")!),
        http: Site(pages: ["https://f/latest.json": (200, feed("1.0.53")), "https://f/list": (200, list), "https://f/get/v1.0.54/latest-swift.json": (200, feed("1.0.54")),
                           "https://f/get/v1.0.52/latest-swift.json": (200, feed("1.0.40")), "https://f/get/v1.0.53/latest-swift.json": (200, feed("1.0.53"))]))

    @Test func earlyBuildsAreOfferedOnlyWhenAskedFor() async throws {
        #expect(try await updates.newer(than: "1.0.53") == nil)
        #expect(try await updates.newer(than: "1.0.53", beta: true)?.version == "1.0.54")
        #expect(try await updates.newer(than: "1.0.54", beta: true) == nil)
    }

    @Test func theListHasTheMacsVersionsNewestFirst() async throws {
        let all = try await updates.listed()
        #expect(all.map(\.version) == ["1.0.54", "1.0.53", "1.0.52", "1.0.51"])
        #expect(all[0].beta && !all[1].beta && all[2].date == "2026-12-20")
        #expect(try await updates.release(all[1]).archive?.url.absoluteString == "https://x/1.0.53.tar.gz")
        // Another version's feed under this one's name is refused; one without a feed has only its page.
        await #expect(throws: UpdateFailure.notGenuine) { try await updates.release(all[2]) }
        #expect(try await updates.release(all[3]).archive == nil)
    }

    /// GitHub's list as it answers: only as many as were asked for, 30 without a number.
    private struct Releases: HTTPClient {
        var all: [String]
        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            let count = URLComponents(string: r.url)?.queryItems?.first { $0.name == "per_page" }?.value.flatMap { Int($0) } ?? 30
            return HTTPResponse(status: 200, body: Data("[\(all.prefix(min(count, 100)).joined(separator: ","))]".utf8))
        }
    }

    @Test func theMacsReleasesAreFoundUnderManyOfTheOtherApps() async throws {
        let has = #""assets":[{"name":"latest-swift.json"}]"#
        let others = (0..<98).map { #"{"tag_name":"\#(["android", "tv", "ios"][$0 % 3])-v1.0.\#($0)","assets":[]}"# }
        let feed = UpdateFeed(.released, http: Releases(all: others + [#"{"tag_name":"v1.1.2",\#(has)}"#, #"{"tag_name":"v1.1.1",\#(has)}"#]))
        #expect(try await feed.listed().map(\.version) == ["1.1.2", "1.1.1"])
    }

    @Test func theChoiceIsKeptAsTheReleasedAppKeepsIt() {
        let s = MemoryStore()
        #expect(UpdateChannel.beta(s) == nil)
        s.set(#"{"channel":"experimental","normal":"beta"}"#, for: UpdateChannel.key)
        #expect(UpdateChannel.beta(s) == true)
        UpdateChannel.set(false, in: s)
        #expect(s.string(UpdateChannel.key) == #"{"channel":"stable","normal":"stable"}"#)
    }
}
