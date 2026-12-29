import Foundation
import Testing
@testable import HarborKit

struct JSRegexTests {
    @Test func basics() {
        let r = JSRegex(#"\b(\d{3,4})p\b"#, "i")
        let m = r.firstMatch("Movie 1080p x264")
        #expect(m?.range(1) == 6..<10)
        #expect(JSRegex(#"[^a-zA-Z0-9](?!^)[([]?((?:19[0-9]|20[012])[0-9])[)\]]?"#).firstMatch("Movie.Name.2024.1080p")?.range(1) == 11..<15)
        #expect(JSRegex(#"(?<![A-Za-z0-9])trailer(?![A-Za-z0-9])"#, "i").test("a Trailer b"))
        #expect(!JSRegex(#"(?<![A-Za-z0-9])trailer(?![A-Za-z0-9])"#, "i").test("atrailer b"))
    }
}
