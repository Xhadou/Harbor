import Foundation
@testable import HarborKit
import Testing

/// The Kotlin and TypeScript apps answer the same file: UsageBookTest.kt, tests/usage-book.test.ts.
struct UsageTests {
    private static let said: JSON.Object = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures/usage.json")
        return try! JSON(parsing: Data(contentsOf: file)).object!
    }()
    private var said: JSON.Object { Self.said }
    private var today: String { said["today"]!.content! }

    private func book() -> UsageBook {
        var b = UsageBook(since: said["since"]!.content!)
        for a in said["adds"]!.array! {
            let o = a.object!
            b.add(.init(day: o.content("day")!, network: .init(rawValue: o.content("network")!)!, kind: .init(rawValue: o.content("kind")!)!, title: o.content("title"), profile: o.content("profile"),
                        quality: o.content("quality"), received: Int64(o.int("received")!), sent: Int64(o.int("sent")!), seconds: o.double("seconds")!), named: o.content("name").map { .init(name: $0) })
        }
        return b
    }

    @Test func sumsAndTitles() {
        for folded in [false, true] {
            var b = book()
            if folded { b.fold(today: today); #expect(b.lines.map(\.day) == said["foldedDays"]!.array!.map { $0.content! }) }
            for (p, want) in said["sums"]!.object! {
                let s = b.sum(.init(rawValue: p)!, today: today), o = want.object!
                #expect([s.received, s.sent, s.wifi, s.mobile] == ["received", "sent", "wifi", "mobile"].map { Int64(o.int($0)!) })
                #expect(s.kinds.reduce(into: [String: Int]()) { $0[$1.key.rawValue] = Int($1.value) } == o.object("kinds")!.reduce(into: [String: Int]()) { $0[$1.key] = Int($1.value.content!)! })
            }
            for (p, want) in said["titles"]!.object! {
                let got = b.titles(.init(rawValue: p)!, today: today, profile: said["profile"]!.content!)
                #expect(got.map { [$0.id, $0.quality, "\($0.total)", $0.perHour.map { "\($0)" }] } == want.array!.map { $0.array!.map(\.content) })
            }
        }
    }

    @Test func whatIsKeptComesBack() throws {
        let b = book()
        #expect(try JSONDecoder().decode(UsageBook.self, from: JSONEncoder().encode(b)) == b)
    }

    @Test func aProfileThatIsGoneLeavesOnlyItsSums() {
        var b = book()
        let before = b.sum(.all, today: today)
        b.forget(profile: "p1")
        #expect(b.sum(.all, today: today) == before)
        #expect(b.titles(.all, today: today, profile: "p1").isEmpty && Set(b.titles.keys) == ["tt4"])
        #expect(!b.lines.contains { $0.profile == "p1" })
    }

    @Test func resetCountsFromToday() {
        var b = book()
        b.toldNear = "2026-12"
        b.reset(today: today)
        #expect(b == UsageBook(since: today))
    }

    @Test func aDayIsTheViewersOwn() {
        let at = Date(timeIntervalSince1970: 1_798_655_400) // 2026-12-30, 20:30 in Greenwich
        #expect(UsageBook.day(at, TimeZone(secondsFromGMT: 0)!) == "2026-12-30")
        #expect(UsageBook.day(at, TimeZone(secondsFromGMT: 5 * 3600 + 1800)!) == "2026-12-31")
    }

    @Test func limits() {
        for l in said["limits"]!.array!.map({ $0.array! }) {
            #expect(MobileLimit(gigabytes: l[0].content.flatMap(Int.init)).state(Int64(l[1].content!)!).rawValue == l[2].content)
        }
    }

    @Test func room() {
        let films = said["saved"]!.array!.map { $0.object! }.map {
            SavedFilm(id: $0.content("id")!, title: $0.content("title")!, name: $0.content("name")!, bytes: Int64($0.int("bytes")!), savedBy: $0.content("savedBy"), watchedAt: $0.int("watchedAt"))
        }
        #expect(StorageRules.titles(films).map { [$0.id, "\($0.bytes)", "\($0.count)", "\($0.watched)"] } == said["savedTitles"]!.array!.map { $0.array!.map { $0.content! } })
        for d in said["due"]!.array!.map({ $0.array! }) {
            let due = StorageRules.due(films, .init(rawValue: d[0].content!)!, profile: "p1", now: Int(d[1].content!)!, playing: Set(d[2].array!.map { $0.content! }))
            #expect(due == d[3].array!.map { $0.content! })
        }
        for f in said["fits"]!.array!.map({ $0.array! }) {
            #expect(StorageRules.fits(Int64(f[0].content!)!, used: Int64(f[1].content!)!, limitGigabytes: f[2].content.flatMap(Int.init)) == (f[3].content == "true"))
        }
    }
}
