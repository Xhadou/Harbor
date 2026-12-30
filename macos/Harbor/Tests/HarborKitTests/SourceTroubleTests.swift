import Foundation
import Testing
@testable import HarborKit

/// What the player says about its source, and why it didn't play.
struct SourceTroubleTests {
    @Test func whatTheServerSaid() {
        #expect(SourceTrouble.answer(403) == "HTTP 403 Forbidden")
        #expect(SourceTrouble.answer(418) == "HTTP 418")
    }

    @Test func onlyTheHostIsNamed() {
        #expect(SourceTrouble.host("https://files.example.org/secret/token/film.mkv?key=1") == "files.example.org")
        #expect(SourceTrouble.host("http://127.0.0.1:8965/a.mkv") == "127.0.0.1:8965")
        #expect(SourceTrouble.host("magnet:?xt=urn:btih:abc") == nil && SourceTrouble.host("/Users/me/film.mkv") == nil && SourceTrouble.host(nil) == nil)
    }

    @Test func aLargeTorrentIsHeavy() {
        #expect(!SourceTrouble.isHeavy(bytes: nil) && !SourceTrouble.isHeavy(bytes: 20 * 1_073_741_824) && SourceTrouble.isHeavy(bytes: 21 * 1_073_741_824))
    }

    @Test func aHostsPlaceNamesWhosePage() throws {
        func place(_ s: String) throws -> RoomPlace? { RoomPlace(try JSON(parsing: s)) }
        #expect(try place(#"{"kind":"person","personId":287}"#)?.about == "287")
        #expect(try place(#"{"kind":"service","service":"netflix"}"#)?.about == "netflix")
        #expect(try place(#"{"kind":"home"}"#)?.about == nil)
    }
}
