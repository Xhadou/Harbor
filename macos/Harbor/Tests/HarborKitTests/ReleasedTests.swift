import Foundation
import Testing
@testable import HarborKit

@Suite struct ReleasedTests {
    private func video(_ s: Int, _ e: Int, _ released: String?) -> Video {
        Video(id: "tt1:\(s):\(e)", season: s, episode: e, released: released)
    }

    @Test func onlyWhatIsOutCounts() {
        let now = 1_700_000_000_000 // November 2023
        let list = releasedEpisodes([video(1, 3, "2030-01-01T00:00:00.000Z"), video(1, 2, "2023-02-01T00:00:00.000Z"), video(1, 1, nil), video(0, 1, "2020-01-01T00:00:00.000Z"), video(1, 4, nil), video(1, 2, "2023-02-01T00:00:00.000Z")], now: now)
        #expect(list.map(\.episode) == [1, 2])
        #expect(releasedEpisodes([video(1, 1, nil), video(1, 2, nil)], now: now).count == 2)
        #expect(releasedEpisodes([video(1, 1, "2030-01-01T00:00:00.000Z")], now: now).isEmpty)
    }

    /// Addons tell a day alone as midnight UTC: in New York that is the evening before.
    @Test func aDayAloneBeginsAtMidnightHere() {
        let evening = isoMs("2026-12-20T01:00:00.000Z"), york = TimeZone(identifier: "America/New_York")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!
        for text in ["2026-12-20T00:00:00.000Z", "2026-12-20"] {
            let v = [video(1, 1, "2026-12-01"), video(1, 2, text)]
            #expect(releasedEpisodes(v, now: evening, zone: york).map(\.episode) == [1])
            #expect(releasedEpisodes(v, now: evening + 5 * 3_600_000, zone: york).map(\.episode) == [1, 2])
            #expect(releasedEpisodes(v, now: evening - 9 * 3_600_000, zone: tokyo).map(\.episode) == [1, 2])
            #expect(EpisodeRules.upTo(v[1], in: v, now: evening, zone: york).map(\.episode) == [1])
            #expect(WatchQueue.new(v, since: evening - 86_400_000, now: evening, zone: york).isEmpty)
            #expect(WatchQueue.pick(v, at: (1, 2), watched: { _ in false }, now: evening, zone: york) == nil)
            var r = Reminder(id: "tt1", name: "Show", now: evening - 86_400_000)
            _ = r.look(at: [v[0]], now: evening - 3_600_000, zone: york)
            #expect(r.look(at: v, now: evening, zone: york) == nil)
            #expect(r.look(at: v, now: evening + 5 * 3_600_000, zone: york) == .episode(1, 2))
        }
        // A time is a time everywhere.
        let v = [video(1, 1, "2026-12-20T00:30:00.000Z")]
        #expect(releasedEpisodes(v, now: evening, zone: york).count == 1 && releasedEpisodes(v, now: evening - 3_600_000, zone: tokyo).isEmpty)
    }
}
