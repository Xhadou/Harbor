import Foundation
import Testing
@testable import HarborKit

struct JSSupportGoldenTests {
    @Test func numbersPrintAndRoundAsJavaScriptDoes() throws {
        let g = try Golden.load("streams-js")
        var failures: [String] = []
        for row in g["numbers"]!.array! {
            let n = row["n"]!.double!
            func check(_ what: String, _ got: String, _ want: String) { if got != want { failures.append("\(what)(\(n)): expected \(want), got \(got)") } }
            check("String", JS.string(n), row["s"]!.string!)
            check("round", JS.string(JS.round(n)), String(describing: row["r"]!.text!))
            for d in 0...3 { check("toFixed\(d)", JS.toFixed(n, d), row["f\(d)"]!.string!) }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(12).joined(separator: "\n"))")
    }

    @Test func parseIntAndFloatReadPrefixes() throws {
        let g = try Golden.load("streams-js")
        var failures: [String] = []
        for row in g["parse"]!.array! {
            let s = row["str"]!.string!
            let i = JS.parseInt(s), f = JS.parseFloat(s)
            if i != row["i"]?.double && !(i == nil && row["i"]?.isNull == true) { failures.append("parseInt(\(s.debugDescription)): expected \(String(describing: row["i"]?.double)), got \(String(describing: i))") }
            // A golden of null is NaN, or an infinity, which JSON cannot hold.
            if f != row["f"]?.double && !((f == nil || f!.isInfinite) && row["f"]?.isNull == true) { failures.append("parseFloat(\(s.debugDescription)): expected \(String(describing: row["f"]?.double)), got \(String(describing: f))") }
        }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
    }

    @Test func datesParseAsTheEngineDoes() throws {
        let g = try Golden.load("streams-js")
        var failures: [String] = []
        for row in g["dates"]!.array! {
            let s = row["d"]!.string!
            let got = JS.parseDate(s, timeZone: TimeZone(identifier: "UTC")!)
            let want = row["t"]!.double
            if got != want { failures.append("Date.parse(\(s.debugDescription)): expected \(String(describing: want)), got \(String(describing: got))") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.joined(separator: "\n"))")
    }

    @Test func caseMappingAndTrimFollowJavaScript() throws {
        let g = try Golden.load("streams-js")
        var failures: [String] = []
        for row in g["lowerUpper"]!.array! {
            let t = row["t"]!.string!
            if JS.lowercased(t) != row["l"]!.string! { failures.append("lower(\(t.debugDescription)): expected \(row["l"]!.string!.debugDescription), got \(JS.lowercased(t).debugDescription)") }
            if JS.uppercased(t) != row["u"]!.string! { failures.append("upper(\(t.debugDescription)): expected \(row["u"]!.string!.debugDescription), got \(JS.uppercased(t).debugDescription)") }
        }
        for row in g["trims"]!.array! {
            let t = row["t"]!.string!
            if JS.trim(t) != row["r"]!.string! { failures.append("trim(\(t.debugDescription))") }
        }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
    }
}

struct JSRegexGoldenTests {
    @Test func everyPatternMatchesAsTheEngineDoes() throws {
        let g = try Golden.load("streams-regex")
        let texts = g["texts"]!.array!.map { $0.string! }
        var failures: [String] = []
        var checked = 0
        for rx in g["rxs"]!.array! {
            let source = rx["p"]!.string!, flags = rx["f"]!.string!
            let re = JSRegex(source, flags)
            for (t, want) in rx["r"]!.array!.enumerated() {
                let hay = JSHaystack(texts[t])
                let all = re.allMatches(hay)
                checked += 1
                var got: String
                if all.isEmpty {
                    got = "0"
                } else {
                    let m = all[0]
                    var groups: [String] = []
                    for gi in 0..<(m.caps.count / 2) {
                        if let r = m.range(gi) { groups.append("\(r.lowerBound),\(r.upperBound)") } else { groups.append("-1,-1") }
                    }
                    got = groups.joined(separator: ";") + "|" + all.map { "\($0.start)-\($0.end)" }.joined(separator: " ")
                }
                let expected = want.string ?? "0"
                if got != expected { failures.append("/\(source)/\(flags) on \(texts[t].debugDescription): expected \(expected), got \(got)") }
            }
        }
        #expect(checked > 5000)
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(15).joined(separator: "\n"))")
    }
}
