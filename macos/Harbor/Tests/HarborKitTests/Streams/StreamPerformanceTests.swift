import Foundation
import Testing
@testable import HarborKit

/// Prints how long a thousand sources take to parse, filter, score and rank. Nothing is asserted on the time, as
/// a loaded machine or a debug build would make it flaky; the target is 60 ms in a release build.
struct StreamPerformanceTests {
    @Test func aThousandSourcesAreRankedQuickly() {
        let raw = CorpusFixture.raw
        let thousand: [AddonStream] = (0..<1000).map { i in
            var s = raw[i % raw.count]
            s.availability = Double(i)
            return s
        }
        var trust = TrustOptions(kind: .movie, expectedTitle: "Fresh Film", expectedYear: 2024)
        trust.strict = false
        var score = ScoreOptions(activeDebrids: [.rd])
        score.preferredLanguages = ["en"]
        score.bandwidthMbps = 40
        let input = PipelineInput(trust: trust, score: score, debrids: [DebridHoldings(slug: .rd)])

        var timings: [Double] = []
        var ranked = 0
        for _ in 0..<(Int(ProcessInfo.processInfo.environment["HARBOR_PERF_LOOPS"] ?? "") ?? 7) {
            let start = ContinuousClock.now
            let result = StreamPipeline.run(library: [], addons: thousand, input: input, clock: Golden.clock)
            let d = ContinuousClock.now - start
            timings.append(Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15)
            ranked = result.picker.all.count
        }
        let parseStart = ContinuousClock.now
        let parsed = thousand.map { StreamParser.parse($0) }
        let pd = ContinuousClock.now - parseStart
        let parseMs = Double(pd.components.seconds) * 1000 + Double(pd.components.attoseconds) / 1e15
        timings.sort()
        #if DEBUG
            let build = "debug"
        #else
            let build = "release"
        #endif
        print("PERF \(build): 1000 sources -> \(ranked) ranked; pipeline best \(String(format: "%.1f", timings[0])) ms, median \(String(format: "%.1f", timings[timings.count / 2])) ms; parse alone \(String(format: "%.1f", parseMs)) ms (\(parsed.count))")
        #expect(ranked > 0)
    }
}
