import Foundation
@testable import HarborKit
import Testing

@Suite struct RecordingPlanTests {
    private let now = 1_700_000_000_000
    private func p(_ from: Double, _ to: Double, _ title: String) -> Programme {
        Programme(title: title, startMs: now + Int(from * 60_000), endMs: now + Int(to * 60_000))
    }

    /// The answers are dvr-modal/utils.ts's own.
    @Test func choices() {
        func ask(_ c: Programme?, _ n: Programme?) -> [String] {
            RecordingPlan.choices(current: c, next: n, nowMs: now).map { "\($0.kind.rawValue) \($0.seconds) \($0.title ?? "-")" }
        }
        #expect(ask(p(-10, 20, "News"), p(20, 50, "Film")) == ["current 1200 News", "current-next 3000 News + Film", "next 3000 Film", "custom 3600 -"])
        #expect(ask(nil, nil) == ["custom 3600 -"])
        #expect(ask(p(-60, 0.2, "End"), p(0.1, 30, "Soon")) == ["current 60 End", "current-next 1800 End + Soon", "custom 3600 -"])
        #expect(ask(nil, p(5, 6, "Short")) == ["custom 3600 -"])
        #expect(ask(p(-1, 300, "Long"), nil) == ["current 18000 Long", "custom 3600 -"])
        #expect([0, 59, 3599, 3600, 5400, 7260].map(RecordingPlan.length) == ["0 min", "1 min", "1h", "1h", "1h 30m", "2h 1m"])
    }

    @Test func names() {
        let at = Date(timeIntervalSince1970: 1_700_000_000), utc = TimeZone(identifier: "UTC")!
        #expect(RecordingPlan.fileName(channel: "A/B: News", programme: "What?", at: at, in: utc) == "AB News - What (2023-11-14 2213)")
        #expect(RecordingPlan.fileName(channel: "One", programme: "  ", at: at, in: utc) == "One (2023-11-14 2213)")
        // Nothing a playlist calls a channel leads out of the folder.
        #expect(RecordingPlan.safe("../../etc/passwd") == "_.._etc_passwd")
        #expect(RecordingPlan.safe("..") == "recording")
        #expect(RecordingPlan.safe("a\u{0}b\nc ") == "a_b_c")
        #expect(RecordingPlan.safe(String(repeating: "字", count: 400)).utf8.count <= 230)
        let folder = URL(filePath: "/tmp/x")
        var there: Set = ["/tmp/x/a.ts", "/tmp/x/a 2.ts"]
        #expect(RecordingPlan.path(in: folder, name: "a", taken: { there.contains($0.path) }).path == "/tmp/x/a 3.ts")
        there = []
        #expect(RecordingPlan.path(in: folder, name: "a", taken: { there.contains($0.path) }).path == "/tmp/x/a.ts")
    }
}
