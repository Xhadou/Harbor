import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// A service is asked with the key of whoever is on, right after a switch too. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct DebridTurnTests {
        private let house = Household()
        private let hash = String(repeating: "ab", count: 20)

        private func torrent() -> ParsedStream {
            var s = AddonStream(addonId: "a", addonName: "Ember")
            s.infoHash = hash; s.title = "Film 1080p"
            var p = StreamParser.parse(s)
            p.cacheVerified[.tb] = true
            return p
        }

        /// Sam's desk has been asked for, and Lea, who has a key of her own, has just come in.
        private func afterTheSwitch() async throws -> (app: AppModel, web: Loopback, asked: Locked<Set<String>>) {
            let asked = Locked<Set<String>>([])
            house.cloud.withLock {
                $0.also = { r in
                    guard r.path.contains("api.torbox.app/") else { return nil }
                    asked.withLock { _ = $0.insert(r.headers["authorization"] ?? "") }
                    return .text(r.method == "GET" ? #"{"success":true,"data":[]}"# : #"{"success":true,"data":{"torrent_id":3}}"#)
                }
            }
            let web = try await house.serve(), set = try await house.tv(web)
            for (p, key) in [(house.me, "sam"), (house.other, "lea")] { #expect(try await set.vault.writeSealedSetting(p.syncId, "tbKey", key)) }
            let app = try await house.app(web, on: house.me)
            await app.trackers.setSource(house.other.syncId, "tbKey", "own")
            #expect(await app.extras.debrids.current().fetcher != nil)
            app.enter(house.other)
            return (app, web, asked)
        }

        @Test func aTorrentIsQueuedWithWhoeverIsOn() async throws {
            let (app, web, asked) = try await afterTheSwitch()
            app.extras.debrids.queue(torrent())
            try await house.until { app.extras.debrids.sending == nil }
            #expect(app.extras.debrids.isQueued(torrent()) && asked.withLock { $0 } == ["Bearer lea"])
            withExtendedLifetime(web) {}
        }

        @Test func linksAreAskedForAheadWithWhoeverIsOn() async throws {
            let (app, web, asked) = try await afterTheSwitch()
            app.change("instantPlaybackPreparation", true)
            app.extras.debrids.prepare([ScoredStream(parsed: torrent(), score: 1, reasons: [], tier: .p1080)], for: SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"))
            try await house.until { !asked.withLock { $0 }.isEmpty }
            #expect(asked.withLock { $0 } == ["Bearer lea"])
            withExtendedLifetime(web) {}
        }

        /// What reads the services without asking anew: whether a source may start, a pasted link, the list's marks.
        @Test func theLastOnesServicesAreGoneAtOnce() async throws {
            let (app, web, _) = try await afterTheSwitch()
            #expect(app.extras.debrids.desk.services.isEmpty)
            // Nobody asks: they are there by themselves.
            try await house.until { app.extras.debrids.desk.slugs == [.tb] }
            withExtendedLifetime(web) {}
        }

        /// Left again before the keys were read: it was hers to ask, and nobody else's account is told.
        @Test func aPressIsNobodyElses() async throws {
            let (app, web, asked) = try await afterTheSwitch()
            app.extras.debrids.queue(torrent())
            app.enter(house.me)
            try await house.until { app.extras.debrids.sending == nil }
            #expect(asked.withLock { $0 }.isEmpty && !app.extras.debrids.isQueued(torrent()))
            #expect(await app.extras.debrids.current().fetcher != nil)
            withExtendedLifetime(web) {}
        }
    }
}
