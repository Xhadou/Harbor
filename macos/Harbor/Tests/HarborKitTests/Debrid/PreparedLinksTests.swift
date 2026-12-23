import Foundation
import Testing
@testable import HarborKit

private final class Clock: @unchecked Sendable { var ms = 1_000_000 }

struct PreparedLinksTests {
    private func want(_ c: Character) -> PreparedLinks.Wanted { .init(TorrentSource(infoHash: String(repeating: c, count: 40)), episode: nil) }

    @Test func oneIsUsedOnceAndOnlyByItsAccount() async {
        let links = PreparedLinks(now: { 1 })
        await links.prepare([want("a")], account: "me") { _ in "http://127.0.0.1/a" }
        #expect(await links.take(want("a"), account: "other") == nil)
        #expect(await links.take(want("b"), account: "me") == nil)
        #expect(await links.take(want("a"), account: "me") == "http://127.0.0.1/a")
        #expect(await links.take(want("a"), account: "me") == nil)
    }

    @Test func goesStaleAndKeepsToItsAllowance() async {
        let clock = Clock(), asked = AskCount()
        let links = PreparedLinks(now: { clock.ms })
        for c in "abcdef0123" { await links.prepare([want(c)], account: "me") { _ in await asked.up(); return "http://127.0.0.1/x" } }
        #expect(await asked.n == PreparedLinks.perMinute)
        clock.ms += PreparedLinks.kept + 1
        #expect(await links.take(want("a"), account: "me") == nil)
    }

    @Test func aFailureLeavesNothing() async {
        let links = PreparedLinks(now: { 1 })
        await links.prepare([want("a")], account: "me") { _ in throw URLError(.timedOut) }
        #expect(await links.take(want("a"), account: "me") == nil)
    }
}

private actor AskCount { var n = 0; func up() { n += 1 } }
