import Testing
@testable import HarborKit

struct SkipTests {
    private func seg(_ kind: SkipKind, _ s: Int, _ e: Int) -> SkipSegment { SkipSegment(kind, s * 1000, e * 1000) }
    private let episode = 2_700_000

    private func json(_ text: String) -> JSON { try! JSON(parsing: text) }

    @Test func earlierSourcesWinOverlaps() {
        let got = mergeSources(
            [
                .aniSkip: SourceAnswer([seg(.intro, 60, 150)]),
                .skipDb: SourceAnswer([seg(.intro, 55, 140), seg(.recap, 0, 40)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.recap, 0, 40), seg(.intro, 60, 150)])
    }

    @Test func titledChaptersFirstThenTheServicesInOrder() {
        let got = mergeSources(
            [
                .introDbApp: SourceAnswer([seg(.outro, 2500, 2600)]),
                .theIntroDb: SourceAnswer([seg(.outro, 2550, 2700), seg(.recap, 0, 30)]),
                .skipDb: SourceAnswer([seg(.intro, 55, 140), seg(.recap, 0, 40)]),
                .aniSkip: SourceAnswer([seg(.intro, 60, 150)]),
                .chapters: SourceAnswer([seg(.intro, 100, 190)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.recap, 0, 40), seg(.intro, 100, 190), seg(.outro, 2550, 2700)])
    }

    @Test func chaptersGuessedByShapeComeLast() {
        let got = mergeSources(
            [
                .chapterShapes: SourceAnswer([seg(.intro, 120, 209)]),
                .introDbApp: SourceAnswer([seg(.intro, 118, 205)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.intro, 118, 205)])
    }

    @Test func oneSegmentPerKindNeverUnioned() {
        // SkipDB's intro after a cold open; IntroDB.app's from another release, not overlapping it.
        let got = mergeSources(
            [
                .skipDb: SourceAnswer([seg(.intro, 120, 210)]),
                .introDbApp: SourceAnswer([seg(.intro, 0, 90), seg(.recap, 300, 330)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.intro, 120, 210), seg(.recap, 300, 330)])
    }

    @Test func anUnusableSegmentDoesNotClaimItsKind() {
        let got = mergeSources(
            [
                .chapters: SourceAnswer([seg(.intro, 10, 11)]),
                .skipDb: SourceAnswer([seg(.intro, 30, 120)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.intro, 30, 120)])
    }

    @Test func vetoDropsBlindSources() {
        // SkipDB finds this file's length out of range for its intro: TheIntroDB and IntroDB.app
        // can't tell, so their intros are left out; their credits and the file's own chapters stay.
        let got = mergeSources(
            [
                .skipDb: SourceAnswer(outOfRange: [.intro]),
                .theIntroDb: SourceAnswer([seg(.intro, 0, 90), seg(.outro, 2550, 2700)]),
                .introDbApp: SourceAnswer([seg(.intro, 10, 100)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.outro, 2550, 2700)])

        let withChapters = mergeSources(
            [
                .chapters: SourceAnswer([seg(.intro, 75, 165)]),
                .skipDb: SourceAnswer(outOfRange: [.intro]),
                .theIntroDb: SourceAnswer([seg(.intro, 0, 90)]),
            ],
            durationMs: episode
        )
        #expect(withChapters == [seg(.intro, 75, 165)])
    }

    @Test func blindSourcesWaitForSkipDb() {
        let answers: [SkipSource: SourceAnswer] = [
            .aniSkip: SourceAnswer([seg(.recap, 0, 40)]),
            .theIntroDb: SourceAnswer([seg(.intro, 45, 135)]),
        ]
        #expect(mergeSources(answers, durationMs: episode, pending: [.skipDb]) == [seg(.recap, 0, 40)])
        #expect(mergeSources(answers.merging([.skipDb: SourceAnswer()]) { $1 }, durationMs: episode) == [seg(.recap, 0, 40), seg(.intro, 45, 135)])
        #expect(mergeSources(answers.merging([.skipDb: SourceAnswer(outOfRange: [.intro])]) { $1 }, durationMs: episode) == [seg(.recap, 0, 40)])
    }

    @Test func nothingBelowAPendingSourceIsTaken() {
        // SkipDB has answered, but the file's own chapters haven't: skipping SkipDB's intro now
        // would skip it again when the chapters came with other times.
        let answers: [SkipSource: SourceAnswer] = [.skipDb: SourceAnswer([seg(.intro, 55, 140)])]
        #expect(mergeSources(answers, durationMs: episode, pending: [.chapters]) == [])
        #expect(mergeSources(answers, durationMs: episode, pending: [.aniSkip]) == [])
        #expect(mergeSources(answers, durationMs: episode, pending: [.theIntroDb]) == [seg(.intro, 55, 140)])
        let chapters = answers.merging([.chapters: SourceAnswer([seg(.intro, 60, 150)])]) { $1 }
        #expect(mergeSources(chapters, durationMs: episode) == [seg(.intro, 60, 150)])
    }

    @Test func previewsNeverStandInForCredits() {
        var preview = seg(.outro, 2650, 2700)
        preview.preview = true
        // TheIntroDB knows only the preview; IntroDB.app's credits before it are still wanted.
        let got = mergeSources(
            [
                .theIntroDb: SourceAnswer([preview]),
                .introDbApp: SourceAnswer([seg(.outro, 2550, 2640)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.outro, 2550, 2640), preview])
        // SkipDB's answer marks its preview, and a preview out of range vetoes no credits.
        let skipDb = SkipTimes.skipDbAnswer(json(
            #"{"segments":{"preview":{"start_ms":2650000,"end_ms":2700000,"match":"out-of-range"},"outro":{"start_ms":2550000,"end_ms":2640000,"confidence":0.9}}}"#
        ))
        #expect(skipDb.outOfRange == [])
        #expect(skipDb.segments == [SkipSegment(.outro, 2_550_000, 2_640_000)])
        let marked = SkipTimes.skipDbAnswer(json(#"{"segments":{"preview":{"start_ms":2650000,"end_ms":2700000,"confidence":0.9}}}"#))
        #expect(marked.segments.count == 1 && marked.segments[0].preview)
    }

    @Test func longCreditsOnlyFromTheLastQuarter() {
        let film = 6_000_000
        // An open-ended credits timing from a shorter cut: two thirds in, it would skip a third of the film.
        #expect(usableSegments([SkipSegment(.outro, 4_000_000, film)], durationMs: film) == [])
        #expect(usableSegments([SkipSegment(.outro, 4_600_000, film)], durationMs: film) == [SkipSegment(.outro, 4_600_000, film)])
    }

    @Test func skipDbOutOfRangeIsSurfacedPerKind() {
        let got = SkipTimes.skipDbAnswer(json(
            #"{"segments":{"intro":{"start_ms":60000,"end_ms":150000,"match":"out-of-range"},"recap":{"start_ms":0,"end_ms":40000,"confidence":0.9,"match":"adjusted"}}}"#
        ))
        #expect(got.outOfRange == [.intro])
        #expect(got.segments == [SkipSegment(.recap, 0, 40_000)])
        #expect(!got.failed)
    }

    @Test func skipDbsOwnShiftIsUndone() {
        // Family Guy S4E27 asked with a 1314 s file: the theme really runs to 31 s.
        let got = SkipTimes.skipDbAnswer(json(
            #"{"segments":{"intro":{"start_ms":-10300,"end_ms":20700,"adjusted":true,"offset_ms":-10300,"match":"shifted","confidence":0.82}}}"#
        ))
        #expect(got.segments == [SkipSegment(.intro, 0, 31_000)])
    }

    @Test func twoSourcesThatAgreeOutvoteOneAlone() {
        let answers: [SkipSource: SourceAnswer] = [
            .skipDb: SourceAnswer([seg(.intro, 21, 52)]),
            .theIntroDb: SourceAnswer([seg(.intro, 0, 30)]),
            .introDbApp: SourceAnswer([seg(.intro, 1, 31)]),
        ]
        #expect(mergeSources(answers, durationMs: episode) == [seg(.intro, 0, 30)])
        let titled = answers.merging([.chapters: SourceAnswer([seg(.intro, 60, 150)])]) { $1 }
        #expect(mergeSources(titled, durationMs: episode) == [seg(.intro, 60, 150)])
    }

    @Test func keepsOnlyUsableSegments() {
        let d = 1_400_000
        let got = usableSegments(
            [
                seg(.intro, 10, 11), // under 2 s
                seg(.intro, 30, 120),
                seg(.outro, 300, 400), // credits in the first half
                seg(.outro, 1300, 1500), // runs past the end: cut
                seg(.recap, 1500, 1600), // after the end
            ],
            durationMs: d
        )
        #expect(got == [seg(.intro, 30, 120), SkipSegment(.outro, 1_300_000, d)])
    }

    @Test func filmCreditsToTheEndKeptHoweverLong() {
        let film = 6_000_000
        // TheIntroDB's credits with no end run to the end of the file: nine minutes.
        let toTheEnd = SkipSegment(.outro, 5_460_000, film)
        let midway = SkipSegment(.outro, 5_000_000, 5_500_000)
        let longIntro = SkipSegment(.intro, 0, 400_000)
        #expect(usableSegments([longIntro, midway, toTheEnd], durationMs: film) == [toTheEnd])
    }

    @Test func creditsSkipKeepsMidCreditsScene() {
        let d = 2_700_000
        let early = SkipSegment(.outro, 2_550_000, 2_640_000) // a scene follows
        let toTheEnd = SkipSegment(.outro, 2_550_000, d)
        let nearlyTheEnd = SkipSegment(.outro, 2_550_000, d - 4_000)
        #expect(!skipsToNext(early, durationMs: d, hasNext: true))
        #expect(skipsToNext(toTheEnd, durationMs: d, hasNext: true))
        #expect(skipsToNext(nearlyTheEnd, durationMs: d, hasNext: true))
        #expect(!skipsToNext(toTheEnd, durationMs: d, hasNext: false))
        #expect(!skipsToNext(SkipSegment(.intro, 60_000, 150_000), durationMs: d, hasNext: true))
    }

    @Test func skippedOncePerPlaybackByKey() {
        let auto = SkipSettings(autoIntro: true)
        var skipped = SkippedSegments()
        let intro = seg(.intro, 60, 150)
        #expect(intro.key == "Intro:60000:150000")
        #expect(!skipButtonWanted(intro, settings: auto, skipped: skipped))
        let first1 = skipped.first(intro)
        #expect(first1)
        // The same segment from a later merge is the same skip: not again, the button instead.
        let first2 = skipped.first(intro)
        #expect(!first2)
        #expect(skipButtonWanted(intro, settings: auto, skipped: skipped))
        var noButton = auto
        noButton.showButton = false
        #expect(!skipButtonWanted(intro, settings: noButton, skipped: skipped))
        #expect(skipButtonWanted(seg(.recap, 0, 40), settings: auto, skipped: skipped))
    }

    @Test func activeEndsJustBeforeTheSegmentDoes() {
        let segs = [seg(.intro, 30, 120)]
        #expect(activeSegment(segs, positionMs: 29_999) == nil)
        #expect(activeSegment(segs, positionMs: 30_000) == segs[0])
        #expect(activeSegment(segs, positionMs: 119_400) == nil)
    }

    @Test func settingsFromTheMac() {
        let s = SkipSettings(settings: json(#"{"autoSkipIntro":true,"showSkipButton":false,"skipButtonHideSec":8}"#).object)
        #expect(s.auto(.intro))
        #expect(!s.auto(.recap))
        #expect(!s.showButton)
        #expect(s.hideAfterSec == 8)
        #expect(SkipSettings(settings: nil) == SkipSettings())
    }

    @Test func aSkipIsTakenBackToWhereTheViewerWas() {
        let intro = seg(.intro, 60, 150)
        #expect(undoAfter(intro, fromMs: 72_000, showing: nil) == SkipUndo([intro], backToMs: 72_000))
        // A later skip, elsewhere, is its own.
        let outro = seg(.outro, 1200, 1290)
        #expect(undoAfter(outro, fromMs: 1_200_000, showing: SkipUndo([intro], backToMs: 72_000)) == SkipUndo([outro], backToMs: 1_200_000))
    }

    @Test func skipsThatRunTogetherAreTakenBackTogether() {
        let recap = seg(.recap, 0, 40)
        let intro = seg(.intro, 40, 130)
        let first = undoAfter(recap, fromMs: 250, showing: nil)
        #expect(undoAfter(intro, fromMs: 40_100, showing: first) == SkipUndo([recap, intro], backToMs: 250))
    }

    @Test func anUndoneSegmentIsOfferedNotSkippedAgain() {
        let auto = SkipSettings(autoIntro: true, autoRecap: true)
        var skipped = SkippedSegments()
        let intro = seg(.intro, 60, 150)
        let first3 = skipped.first(intro)
        #expect(first3)
        skipped.undo(intro)
        let first4 = skipped.first(intro)
        #expect(!first4)
        #expect(skipButtonWanted(intro, settings: auto, skipped: skipped))
        // A better source moves it a little: still the one the viewer went back to.
        let moved = seg(.intro, 63, 152)
        let first5 = skipped.first(moved)
        #expect(!first5)
        #expect(skipButtonWanted(moved, settings: auto, skipped: skipped))
        // Anything else is skipped as before.
        let first6 = skipped.first(seg(.recap, 0, 59))
        #expect(first6)
        let first7 = skipped.first(seg(.intro, 600, 690))
        #expect(first7)
    }

    @Test func aButtonSkipTakenBackIsNotThenSkippedByItself() {
        var skipped = SkippedSegments()
        let recap = seg(.recap, 0, 40)
        skipped.undo(recap)
        let first8 = skipped.first(recap)
        #expect(!first8)
    }

    // What the other services send and what they are asked.

    @Test func theIntroDbListsSpansWithGapsFilled() {
        let got = SkipTimes.theIntroDbAnswer(json(
            #"{"intro":[{"start_ms":5000,"end_ms":95000}],"recap":[{"end_ms":30000}],"credits":[{"start_ms":2550000}],"preview":[{"start_ms":2650000,"end_ms":2700000},{"start_ms":10,"end_ms":5}]}"#
        ), durationMs: 2_700_000)
        #expect(got.segments == [
            SkipSegment(.intro, 5_000, 95_000), SkipSegment(.recap, 0, 30_000), SkipSegment(.outro, 2_550_000, 2_700_000),
            SkipSegment(.outro, 2_650_000, 2_700_000, preview: true),
        ])
        // With no length to fill an open end with, such a span is left out.
        #expect(SkipTimes.theIntroDbAnswer(json(#"{"credits":[{"start_ms":2550000}]}"#), durationMs: 0).segments == [])
    }

    @Test func introDbAppGivesOneOfEachKind() {
        let got = SkipTimes.introDbAppAnswer(json(#"{"intro":{"start_ms":1000,"end_ms":91000},"outro":{"start_ms":5,"end_ms":5},"recap":{"start_ms":0,"end_ms":900,"match":"out-of-range"}}"#))
        #expect(got.segments == [SkipSegment(.intro, 1_000, 91_000)])
    }

    @Test func aniSkipTimesAreSortedAndNamedByKind() {
        let body = json(#"{"found":true,"results":[{"skipType":"ed","interval":{"startTime":1320.5,"endTime":1410}},{"skipType":"op","interval":{"startTime":120,"endTime":209.25}},{"skipType":"recap","interval":{"startTime":0,"endTime":30}},{"interval":{"startTime":1}}]}"#)
        #expect(SkipTimes.aniSkipAnswer(body).segments == [
            SkipSegment(.recap, 0, 30_000), SkipSegment(.intro, 120_000, 209_250), SkipSegment(.outro, 1_320_500, 1_410_000),
        ])
        #expect(SkipTimes.aniSkipAnswer(json(#"{"found":false,"results":[]}"#)).segments == [])
    }

    @Test func kitsuMappingsGiveTheMalId() {
        let body = json(#"{"data":[{"attributes":{"externalSite":"anidb","externalId":"1"}},{"attributes":{"externalSite":"myanimelist/anime","externalId":"nope"}},{"attributes":{"externalSite":"myanimelist/anime","externalId":"5114"}}]}"#)
        #expect(SkipTimes.malId(inKitsuMappings: body) == 5114)
        #expect(SkipTimes.malId(inKitsuMappings: nil) == nil)
    }

    @Test func idsAndAddresses() {
        #expect(SkipTimes.target(titleId: "tt0903747", videoId: "tt0903747:2:5") == SkipTimes.Target(season: 2, episode: 5, imdb: "tt0903747", kitsu: nil))
        #expect(SkipTimes.target(titleId: "kitsu:42", videoId: "kitsu:42:8") == SkipTimes.Target(season: nil, episode: 8, imdb: nil, kitsu: 42))
        #expect(SkipTimes.target(titleId: "tt1", videoId: "tt1").episode == nil)
        #expect(SkipTimes.cacheKey(videoId: "tt1:1:2", durationMs: 2_700_999) == "tt1:1:2|2700")
        #expect(SkipTimes.skipDbURL(imdb: "tt1", season: 1, episode: 2, durationSec: 2700) == "https://api.skipdb.tv/api/segments?imdb_id=tt1&season=1&episode=2&duration=2700")
        #expect(SkipTimes.theIntroDbURL(imdb: "tt1", season: nil, episode: nil, durationMs: 0) == "https://api.theintrodb.org/v4/media?imdb_id=tt1")
        #expect(SkipTimes.aniSkipURL(mal: 5114, episode: 3, durationSec: 1440) == "https://api.aniskip.com/v2/skip-times/5114/3?types=op&types=ed&types=mixed-op&types=mixed-ed&types=recap&episodeLength=1440")
    }
}
