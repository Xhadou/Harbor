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

    @Test func aChapterAsLongAsAThemeGivesTheFilesOwnTimes() {
        let got = mergeSources(
            [
                .chapterShapes: SourceAnswer([seg(.intro, 120, 209)]),
                .introDbApp: SourceAnswer([seg(.intro, 118, 205)]),
            ],
            durationMs: episode
        )
        #expect(got == [seg(.intro, 120, 209)])
        // One of any other length is only a guess: a service goes before it.
        let guessed = mergeSources([.chapterShapes: SourceAnswer([seg(.intro, 0, 45)]), .introDbApp: SourceAnswer([seg(.intro, 118, 205)])], durationMs: episode)
        #expect(guessed == [seg(.intro, 118, 205)])
        #expect(mergeSources([.chapterShapes: SourceAnswer([seg(.intro, 0, 45)])], durationMs: episode) == [seg(.intro, 0, 45)])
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

    @Test func whatIsNotCheckedWaitsForSkipDb() {
        let answers: [SkipSource: SourceAnswer] = [
            .aniSkip: SourceAnswer([seg(.recap, 0, 40)]),
            .theIntroDb: SourceAnswer([seg(.intro, 45, 135)]),
        ]
        #expect(mergeSources(answers, durationMs: episode, pending: [.skipDb]) == [])
        #expect(mergeSources(answers.merging([.skipDb: SourceAnswer()]) { $1 }, durationMs: episode) == [seg(.recap, 0, 40), seg(.intro, 45, 135)])
        #expect(mergeSources(answers.merging([.skipDb: SourceAnswer(outOfRange: [.intro])]) { $1 }, durationMs: episode) == [seg(.recap, 0, 40)])
    }

    @Test func onlyWhatCanNoLongerBeBeatenIsTakenEarly() {
        // SkipDB has answered, but the file's own chapters haven't: skipping SkipDB's intro now
        // would skip it again when the chapters came with other times.
        let answers: [SkipSource: SourceAnswer] = [.skipDb: SourceAnswer([seg(.intro, 55, 140)])]
        #expect(mergeSources(answers, durationMs: episode, pending: [.chapters]) == [])
        #expect(mergeSources(answers, durationMs: episode, pending: [.aniSkip]) == [])
        #expect(mergeSources(answers, durationMs: episode, pending: [.theIntroDb]) == [seg(.intro, 55, 140)])
        let chapters = answers.merging([.chapters: SourceAnswer([seg(.intro, 60, 150)])]) { $1 }
        #expect(mergeSources(chapters, durationMs: episode) == [seg(.intro, 60, 150)])
        // Two that agree: the other two together have less. One that disagrees with SkipDB leaves it open.
        let both = answers.merging([.aniSkip: SourceAnswer([seg(.intro, 57, 143)])]) { $1 }
        #expect(mergeSources(both, durationMs: episode, pending: [.theIntroDb, .introDbApp]) == [seg(.intro, 57, 143)])
        let apart = answers.merging([.aniSkip: SourceAnswer([seg(.intro, 200, 290)])]) { $1 }
        #expect(mergeSources(apart, durationMs: episode, pending: [.theIntroDb, .introDbApp]) == [])
        // Nothing is weightier than what the file says itself.
        #expect(mergeSources(chapters, durationMs: episode, pending: [.aniSkip, .theIntroDb, .introDbApp]) == [seg(.intro, 60, 150)])
    }

    @Test func introsBeginInTheFirstHalfAndCreditsInTheLastThird() {
        let d = 1_440_000
        let swapped = [seg(.intro, 1310, 1400), seg(.outro, 76, 166), seg(.recap, 500, 560), seg(.outro, 904, 994)]
        #expect(usableSegments(swapped, durationMs: d) == [])
        let right = [seg(.intro, 700, 790), seg(.recap, 300, 330), seg(.outro, 1000, 1090)]
        #expect(usableSegments(right, durationMs: d) == right)
    }

    @Test func aLoneTimingForAnotherLengthIsNotShown() {
        func answer(_ length: Double) -> SourceAnswer {
            SkipTimes.aniSkipAnswer(json(#"{"found":true,"results":[{"interval":{"startTime":60,"endTime":150},"skipType":"op","episodeLength":\#(length)}]}"#), durationMs: 1_440_000)
        }
        #expect(mergeSources([.aniSkip: answer(1441.5)], durationMs: 1_440_000) == [seg(.intro, 60, 150)])
        #expect(mergeSources([.aniSkip: answer(1446)], durationMs: 1_440_000) == [seg(.intro, 60, 150)])
        #expect(mergeSources([.aniSkip: answer(1452)], durationMs: 1_440_000) == [])
        // The nearer its length, the more it takes to outweigh it.
        let other: [SkipSource: SourceAnswer] = [.introDbApp: SourceAnswer([seg(.intro, 90, 180)])]
        #expect(mergeSources(other.merging([.aniSkip: answer(1441.5)]) { $1 }, durationMs: 1_440_000) == [seg(.intro, 60, 150)])
        #expect(mergeSources(other.merging([.aniSkip: answer(1452)]) { $1 }, durationMs: 1_440_000) == [seg(.intro, 90, 180)])
    }

    @Test func aRecapThatCrossesIntoTheIntroByAMomentStays() {
        let got = mergeSources([.skipDb: SourceAnswer([SkipSegment(.recap, 0, 60_100), seg(.intro, 60, 152)])], durationMs: 1_448_000)
        #expect(got.count == 2 && got[0].kind == .recap && got[1].endMs == 152_000 && got[0].endMs <= got[1].startMs)
    }

    /// What the services said of real episodes, and where the opening and the ending are.
    @Test func realAnswersGiveTheRightTimes() throws {
        for c in try fixture("skip-answers").array! {
            let d = c["length"]!.looseInt!
            let got = mergeSources([
                .aniSkip: SkipTimes.aniSkipAnswer(c["aniSkip"], any: c["aniSkipAny"], durationMs: d), .skipDb: SkipTimes.skipDbAnswer(c["skipDb"]),
                .theIntroDb: SkipTimes.theIntroDbAnswer(c["theIntroDb"], durationMs: d), .introDbApp: SkipTimes.introDbAppAnswer(c["introDbApp"]),
            ], durationMs: d)
            for (field, kind) in [("intro", SkipKind.intro), ("outro", .outro)] {
                // Not in the file: nobody knows.
                guard let wanted = c[field] else { continue }
                let start = got.first { $0.kind == kind && !$0.preview }?.startMs
                let right = if let at = wanted.looseInt { start.map { abs($0 - at * 1000) <= 5_000 } ?? false } else { start == nil }
                #expect(right, "\(c["what"]!.text!), \(d / 1000) s, \(field): \(start ?? -1)")
            }
        }
    }

    @Test func creditsThatNearlyAgreeOutweighOneSevenMinutesEarly() {
        let d = 2_885_000
        let answers: [SkipSource: SourceAnswer] = [
            .skipDb: SourceAnswer(claims: [SkipClaim(seg(.outro, 2434, 2500), weight: 0.6, checked: false)]),
            .theIntroDb: SourceAnswer([seg(.outro, 2842, 2885)]), .introDbApp: SourceAnswer([seg(.outro, 2849, 2885)]),
        ]
        #expect(mergeSources(answers, durationMs: d) == [seg(.outro, 2842, 2885)])
        // Openings are told to the second: these two are different ones.
        #expect(mergeSources([.theIntroDb: SourceAnswer([seg(.intro, 60, 150)]), .introDbApp: SourceAnswer([seg(.intro, 72, 162)])], durationMs: d) == [seg(.intro, 60, 150)])
    }

    @Test func timesOfAnotherReleaseAreLeftOut() {
        let shorter = json(#"{"found":true,"results":[{"interval":{"startTime":81,"endTime":171},"skipType":"op","episodeLength":1430}]}"#)
        let known = SkipTimes.aniSkipAnswer(nil, any: shorter, durationMs: 1_452_000)
        #expect(known.segments == [] && known.elsewhere == [seg(.intro, 81, 171)])
        // TheIntroDB tells that release's opening, so its ending is that one's too; IntroDB.app tells something else.
        let answers: [SkipSource: SourceAnswer] = [
            .aniSkip: known,
            .theIntroDb: SourceAnswer([seg(.intro, 80, 170), seg(.outro, 1310, 1400)]),
            .introDbApp: SourceAnswer([seg(.intro, 109, 199)]),
        ]
        #expect(mergeSources(answers, durationMs: 1_452_000) == [seg(.intro, 109, 199)])
        // SkipDB held its times against the length: with it behind them they are this one's too.
        #expect(mergeSources(answers.merging([.skipDb: SourceAnswer([seg(.intro, 81, 171)])]) { $1 }, durationMs: 1_452_000) == [seg(.intro, 81, 171), seg(.outro, 1310, 1400)])
        // For a length AniSkip itself takes, they stand.
        #expect(SkipTimes.aniSkipAnswer(shorter, any: shorter, durationMs: 1_440_000).elsewhere == [])
    }

    @Test func anOpeningInTheMiddleOfASureRecapIsAnotherReleases() {
        // The longer release has a card of 16 s before all else.
        let recap = SkipTimes.aniSkipAnswer(json(#"{"found":true,"results":[{"interval":{"startTime":17,"endTime":66},"skipType":"recap","episodeLength":1463.5}]}"#), durationMs: 1_464_000)
        let blind: [SkipSource: SourceAnswer] = [.theIntroDb: SourceAnswer([seg(.intro, 49, 141)]), .introDbApp: SourceAnswer([seg(.intro, 49, 141)])]
        #expect(mergeSources(blind, durationMs: 1_464_000) == [seg(.intro, 49, 141)])
        #expect(mergeSources(blind.merging([.aniSkip: recap]) { $1 }, durationMs: 1_464_000) == [seg(.recap, 17, 66)])
    }

    @Test func aSkipIsNotOfferedWithOnlyAMomentLeft() {
        let intro = seg(.intro, 60, 150)
        #expect(worthSkipping(intro, positionMs: 60_000, offered: false) && worthSkipping(intro, positionMs: 145_000, offered: false))
        #expect(!worthSkipping(intro, positionMs: 145_100, offered: false))
        // The button that is up stays to the end.
        #expect(worthSkipping(intro, positionMs: 149_000, offered: true))
        // A short card: its first half.
        let card = seg(.intro, 60, 66)
        #expect(worthSkipping(card, positionMs: 62_900, offered: false) && !worthSkipping(card, positionMs: 63_100, offered: false))
        #expect(worthSkipping(seg(.outro, 1300, 1400), positionMs: 1_399_000, offered: false))
    }

    @Test func whatTheViewerMetKeepsItsTimes() {
        let met = seg(.intro, 60, 150), recap = seg(.recap, 0, 40)
        #expect(keeping([], in: [recap, met]) == [recap, met])
        // A late answer moves the opening: not the one that was offered.
        #expect(keeping([met], in: [recap, seg(.intro, 82, 172), seg(.outro, 1300, 1390)]) == [recap, met, seg(.outro, 1300, 1390)])
        // Nor does it go, or get company it overlaps.
        #expect(keeping([met], in: [seg(.recap, 0, 70)]) == [met])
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
        #expect(SkipTimes.aniSkipAnswer(body, durationMs: episode).segments == [
            SkipSegment(.recap, 0, 30_000), SkipSegment(.intro, 120_000, 209_250), SkipSegment(.outro, 1_320_500, 1_410_000),
        ])
        #expect(SkipTimes.aniSkipAnswer(json(#"{"found":false,"results":[]}"#), durationMs: episode).segments == [])
    }

    @Test func kitsuMappingsGiveTheMalId() {
        let body = json(#"{"data":[{"attributes":{"externalSite":"anidb","externalId":"1"}},{"attributes":{"externalSite":"myanimelist/anime","externalId":"nope"}},{"attributes":{"externalSite":"myanimelist/anime","externalId":"5114"}}]}"#)
        #expect(SkipTimes.malId(inKitsuMappings: body) == 5114)
        #expect(SkipTimes.malId(inKitsuMappings: nil) == nil)
    }

    @Test func idsAndAddresses() {
        #expect(SkipTimes.cacheKey(videoId: "tt1:1:2", durationMs: 2_700_999) == "tt1:1:2|2700")
        #expect(SkipTimes.skipDbURL(imdb: "tt1", season: 1, episode: 2, durationSec: 2700) == "https://api.skipdb.tv/api/segments?imdb_id=tt1&season=1&episode=2&duration=2700")
        #expect(SkipTimes.theIntroDbURL(SkipPlace(titleId: "tt1", numbers: nil, aired: nil, imdb: nil)!) == "https://api.theintrodb.org/v4/media?imdb_id=tt1")
        #expect(SkipTimes.aniSkipURL(mal: 5114, episode: 3, durationSec: 1440) == "https://api.aniskip.com/v2/skip-times/5114/3?types=op&types=ed&types=mixed-op&types=mixed-ed&types=recap&episodeLength=1440")
    }
}
