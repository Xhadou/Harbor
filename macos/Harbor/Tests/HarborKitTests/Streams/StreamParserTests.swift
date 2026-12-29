import Foundation
import Testing
@testable import HarborKit

struct StreamParserGoldenTests {
    @Test func everyStreamParsesAsTheTypeScriptDid() throws {
        let g = try Golden.load("streams-parse")
        let addons = g["addons"]!.array!
        let streams = g["streams"]!.array!
        let parsed = g["parsed"]!.array!
        var failures: [String] = []
        for (i, raw) in streams.enumerated() {
            let got = goldenFields(StreamParser.parse(Golden.stream(raw, addons: addons)))
            if let d = jsonDifference(parsed[i], got) {
                failures.append("#\(i) \(d)\n   input: \(raw.serialized.prefix(300))")
            }
        }
        #expect(streams.count > 1500)
        #expect(failures.isEmpty, "\(failures.count) of \(streams.count) differ:\n\(failures.prefix(12).joined(separator: "\n"))")
    }
}
