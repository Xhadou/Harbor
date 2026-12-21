import Foundation
import Testing
@testable import HarborKit

/// Checked against what `src/lib/i18n/translate.ts` answers (`scripts/native-strings.mjs --golden`).
struct WordsTests {
    @Test func everyLanguageAnswersLikeTheCurrentApp() throws {
        let fx = try fixture("words")
        func table(_ code: String) throws -> [String: String] {
            var out: [String: String] = [:]
            for (key, value) in try #require(fx["tables"]?[code]?.object) { out[key] = value.string }
            return out
        }
        let english = try table("en")
        var words: [String: Words] = [:]
        for l in Words.languages { words[l.code] = Words(language: l.code, table: try table(l.code), english: english) }

        let cases = try #require(fx["cases"]?.array)
        #expect(cases.count > 1000)
        var wrong: [String] = []
        for c in cases {
            let row = try #require(c.array)
            let code = row[0].string!, key = row[1].string!, want = row[3].string!
            var vars: Words.Vars = [:]
            for (name, value) in try #require(row[2].object) {
                if let s = value.string { vars[name] = s; continue }
                let d = value.double!
                if d.rounded() == d { vars[name] = Int(d) } else { vars[name] = d }
            }
            let got = words[code]!.text(key, vars)
            if got != want { wrong.append("\(code) \(key): \(got) ≠ \(want)") }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")
    }

    @Test func codesAreReadLeniently() {
        #expect(Words.normalize("pt-BR") == "pt")
        #expect(Words.normalize(" ZH_hans ") == "zh")
        #expect(Words.normalize("xx") == "en")
        #expect(Words.normalize(nil) == "en")
    }

    @Test func aMissingWordFallsBackToEnglishThenItsKey() {
        let w = Words(language: "de", table: ["Play": "Abspielen"], english: ["common.back": "Back"])
        #expect(w.text("Play") == "Abspielen")
        #expect(w.text("common.back") == "Back")
        #expect(w.text("Season {n}", ["n": 2]) == "Season 2")
    }
}
