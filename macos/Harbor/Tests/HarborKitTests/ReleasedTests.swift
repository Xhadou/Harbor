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
}
