import Testing
@testable import HarborKit

struct UpNextTests {
    private let d = 1_500_000
    private let lead = 45_000
    private func credits(_ s: Int, _ e: Int? = nil) -> SkipSegment { SkipSegment(.outro, s * 1000, (e ?? d / 1000) * 1000) }
    private func plan(
        _ segments: [SkipSegment] = [], durationMs: Int? = nil, leadMs: Int? = nil,
        hasNext: Bool = true, autoPlay: Bool = true, autoSkipOutro: Bool = false
    ) -> UpNextPlan? {
        upNextPlan(segments: segments, durationMs: durationMs ?? d, leadMs: leadMs ?? lead, hasNext: hasNext, autoPlay: autoPlay, autoSkipOutro: autoSkipOutro)
    }

    @Test func leadFromTheSetting() {
        #expect(nextEpisodeLeadMs(settingSec: -1, durationMs: 1_500_000) == 45_000)
        #expect(nextEpisodeLeadMs(settingSec: -1, durationMs: 200_000) == 15_000)
        #expect(nextEpisodeLeadMs(settingSec: -1, durationMs: 600_000) == 24_000)
        #expect(nextEpisodeLeadMs(settingSec: 0, durationMs: 1_500_000) == 0)
        #expect(nextEpisodeLeadMs(settingSec: 90, durationMs: 1_500_000) == 90_000)
    }

    @Test func cardComesWithTheCredits() {
        #expect(plan([credits(1200)]) == UpNextPlan(showAtMs: 1_200_000, countdownMs: 45_000, atCredits: true))
    }

    @Test func creditsInsideTheLeadLeaveTheCardAtTheLead() {
        #expect(plan([credits(1470)]) == UpNextPlan(showAtMs: 1_455_000, countdownMs: 45_000, atCredits: false))
        // 1200 s in a 1230 s file is inside its 45 s lead.
        #expect(plan([credits(1200, 1230)], durationMs: 1_230_000) == UpNextPlan(showAtMs: 1_185_000, countdownMs: 45_000, atCredits: false))
    }

    @Test func withoutCreditsTheLastFourPercent() {
        #expect(plan() == UpNextPlan(showAtMs: 1_455_000, countdownMs: 45_000, atCredits: false))
        // An intro is no credits.
        #expect(plan([SkipSegment(.intro, 60_000, 150_000)])?.showAtMs == 1_455_000)
    }

    @Test func noCard() {
        #expect(plan(leadMs: 0) == nil)
        #expect(plan(durationMs: 120_000, leadMs: 15_000) == nil)
        #expect(plan([credits(1200)], hasNext: false) == nil)
        #expect(plan(durationMs: 0) == nil)
    }

    @Test func theCountdown() {
        #expect(plan([credits(1200)], autoPlay: false)?.countdownMs == nil)
        #expect(plan([credits(1200)], autoSkipOutro: true)?.countdownMs == 5_000)
        // Auto-skip credits shortens only a card that sits at the credits.
        #expect(plan(autoSkipOutro: true)?.countdownMs == 45_000)
        #expect(plan([credits(1470)], autoSkipOutro: true)?.countdownMs == 45_000)
        // A lead longer than the file counts what there is.
        #expect(plan(durationMs: 160_000, leadMs: 200_000) == UpNextPlan(showAtMs: 0, countdownMs: 160_000, atCredits: false))
    }

    @Test func secondsLeft() {
        let p = plan([credits(1200)])!
        #expect(upNextLeftMs(p, positionMs: 1_200_000, durationMs: d) == 45_000)
        #expect(upNextLeftMs(p, positionMs: 1_210_000, durationMs: d) == 35_000)
        #expect(upNextLeftMs(p, positionMs: 1_300_000, durationMs: d) == 0)
        // The file's end comes first: a plan from before the length settled.
        #expect(upNextLeftMs(p, positionMs: 1_230_000, durationMs: 1_240_000) == 10_000)
        #expect(upNextLeftMs(plan([credits(1200)], autoPlay: false)!, positionMs: 1_210_000, durationMs: d) == nil)
    }

    @Test func dueFromTheMarkToJustBeforeTheEnd() {
        let p = plan([credits(1200)])!
        #expect(!upNextDue(p, positionMs: 1_199_999, durationMs: d))
        #expect(upNextDue(p, positionMs: 1_200_000, durationMs: d))
        // A seek past the mark leaves it up; back before the mark, it goes until the mark comes again.
        #expect(upNextDue(p, positionMs: 1_480_000, durationMs: d))
        #expect(!upNextDue(p, positionMs: 1_100_000, durationMs: d))
        #expect(upNextDue(p, positionMs: 1_250_000, durationMs: d))
        #expect(!upNextDue(p, positionMs: d - 500, durationMs: d))
    }

    @Test func creditsInTheFirstHalfNeverBringTheCard() {
        // Dropped by the merge, and the plan never takes them either.
        let early = credits(600, 720)
        #expect(mergeSources([.skipDb: SourceAnswer([early])], durationMs: d) == [])
        #expect(plan(mergeSources([.skipDb: SourceAnswer([early])], durationMs: d))?.showAtMs == 1_455_000)
        #expect(plan([early]) == UpNextPlan(showAtMs: 1_455_000, countdownMs: 45_000, atCredits: false))
    }

    @Test func autoPlayOffWithAutoSkipCreditsOffersTheCardAndNeverSeeks() {
        let c = credits(1200)
        let p = plan([c], autoPlay: false, autoSkipOutro: true)!
        #expect(p.showAtMs == 1_200_000)
        #expect(p.countdownMs == nil)
        #expect(upNextLeftMs(p, positionMs: 1_250_000, durationMs: d) == nil)
        #expect(!autoSkips(c, settings: SkipSettings(autoOutro: true), plan: p))
        // Nor does the pill come for the credits the card stands for.
        #expect(cardStandsFor(c, plan: p))
    }

    @Test func autoSkipCreditsWithNoNextEpisodeSeeksAsBefore() {
        let c = credits(1200, 1400)
        let p = plan([c], hasNext: false, autoSkipOutro: true)
        #expect(p == nil)
        #expect(autoSkips(c, settings: SkipSettings(autoOutro: true), plan: p))
        #expect(!cardStandsFor(c, plan: p))
        #expect(!skipsToNext(c, durationMs: d, hasNext: false))
        // To the end of the file: still a seek, there being nothing to go on to.
        #expect(!skipsToNext(credits(1200), durationMs: d, hasNext: false))
    }

    @Test func otherPartsSkipAsTheyDid() {
        let p = plan([credits(1200)])
        let intro = SkipSegment(.intro, 60_000, 150_000)
        #expect(autoSkips(intro, settings: SkipSettings(autoIntro: true), plan: p))
        #expect(!autoSkips(intro, settings: SkipSettings(), plan: p))
        #expect(!cardStandsFor(intro, plan: p))
    }
}
