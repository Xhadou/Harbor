import Foundation
import Testing
@testable import HarborKit

/// A value a test hands over when it chooses, which whoever waits for it can be cancelled out of.
private final class Gate<T: Sendable>: Sendable {
    private let stream: AsyncStream<T>
    private let continuation: AsyncStream<T>.Continuation

    init() { (stream, continuation) = AsyncStream<T>.makeStream() }

    func complete(_ v: T) { continuation.yield(v); continuation.finish() }

    func wait() async throws -> T {
        for await v in stream { return v }
        throw CancellationError()
    }
}

struct SkipArrivalTests {
    private let episode = 2_700_000
    private let recap = SkipSegment(.recap, 0, 40_000)
    private let intro = SkipSegment(.intro, 60_000, 150_000)

    private func collect(_ s: AsyncStream<[SkipSegment]>) async -> [[SkipSegment]] {
        var out: [[SkipSegment]] = []
        for await m in s { out.append(m) }
        return out
    }

    @Test func aFastSourceArrivesBeforeASlowOneAnswers() async {
        let slow = Gate<SourceAnswer>()
        let cache = SkipCache()
        let stream = lookUp(key: "tt1:1:2|2700", cache: cache, durationMs: episode) { [recap] in
            [.aniSkip: { SourceAnswer([recap]) }, .theIntroDb: { try await slow.wait() }]
        }
        var got: [SkipSegment]?
        for await m in stream where !m.isEmpty { got = m; break }
        #expect(got == [recap])
        #expect(cache["tt1:1:2|2700"] == nil)
    }

    @Test func aWeakAnswerWaitsForTheSourceAboveIt() async throws {
        let chapters = Gate<SourceAnswer>()
        let intro = intro
        let seen = Task {
            await collect(lookUp(key: "k", cache: SkipCache(), durationMs: episode) {
                [.chapters: { try await chapters.wait() }, .skipDb: { SourceAnswer([SkipSegment(.intro, 55_000, 140_000)]) }]
            })
        }
        try await Task.sleep(for: .milliseconds(200))
        chapters.complete(SourceAnswer([intro]))
        let all = await seen.value
        // SkipDB had answered; nothing was published while the chapters above it were still being read.
        let early = all.dropLast().allSatisfy { $0.isEmpty }
        #expect(early)
        #expect(all.last == [intro])
    }

    @Test func eachArrivalIsPublished() async {
        let second = Gate<SourceAnswer>()
        let (recap, intro) = (recap, intro)
        let seen = await collect(lookUp(key: "k", cache: SkipCache(), durationMs: episode) {
            [
                .aniSkip: { SourceAnswer([recap]) },
                .skipDb: { try await second.wait() },
                .chapters: { second.complete(SourceAnswer([intro])); return SourceAnswer() },
            ]
        })
        #expect(seen.last == [recap, intro])
        #expect(seen.count >= 2)
    }

    @Test func aFailedSourceIsNotCached() async {
        struct Timeout: Error {}
        let cache = SkipCache()
        let intro = intro
        let got = await collect(lookUp(key: "k", cache: cache, durationMs: episode) {
            [.skipDb: { throw Timeout() }, .aniSkip: { SourceAnswer([intro]) }]
        }).last
        #expect(got == [intro])
        #expect(cache["k"] == nil)

        let chapters = await collect(lookUp(key: "k", cache: cache, durationMs: episode) {
            [.chapters: { .failed }, .aniSkip: { SourceAnswer([intro]) }]
        }).last
        #expect(chapters == [intro])
        #expect(cache["k"] == nil)
    }

    @Test func aCleanAnswerIsCachedAndAskedNoMore() async {
        let cache = SkipCache()
        let intro = intro
        _ = await collect(lookUp(key: "k", cache: cache, durationMs: episode) {
            [.skipDb: { SourceAnswer() }, .aniSkip: { SourceAnswer([intro]) }]
        })
        #expect(cache["k"] == [intro])
        let asked = Asked()
        let again = await collect(lookUp(key: "k", cache: cache, durationMs: episode) { asked.mark(); return [:] })
        #expect(again == [[intro]])
        #expect(!asked.value)
    }

    @Test func nothingAnywhereIsCachedAsNothing() async {
        let cache = SkipCache()
        _ = await collect(lookUp(key: "k", cache: cache, durationMs: episode) { [.skipDb: { SourceAnswer() }] })
        #expect(cache["k"] == [])
    }

    @Test func theChapterReadGivesUpAtItsTimeBox() async {
        #expect(Chapters.timeBoxMs == 4_000)
        let got = await Chapters.segments(url: "https://example.invalid/film.mkv", durationMs: episode, timeBox: .milliseconds(50)) { _ in
            try await Task.sleep(for: .seconds(600))
            return []
        }
        #expect(got.titled.failed)
        #expect(got.shaped.failed)
    }

    @Test func aReadThatFailsCountsAsFailed() async {
        struct Offline: Error {}
        let got = await Chapters.segments(url: "https://example.invalid/film.mkv", durationMs: episode) { _ in throw Offline() }
        #expect(got.titled.failed && got.shaped.failed)
        // Not a link: nothing to read, and nothing wrong.
        let local = await Chapters.segments(url: nil, durationMs: episode) { _ in throw Offline() }
        #expect(!local.titled.failed && local.titled.segments.isEmpty)
    }

    @Test func chaptersSplitIntoTitledAndShaped() async {
        let got = await Chapters.segments(url: "https://example.invalid/ep.mkv", durationMs: 1_435_000) { _ in
            [Chapter(0, "Previously"), Chapter(30_000, "Chapter 2"), Chapter(119_000, "Chapter 3"), Chapter(1_320_000, "Chapter 4"), Chapter(1_410_000, "Chapter 5")]
        }
        #expect(got.titled.segments == [SkipSegment(.recap, 0, 30_000)])
        #expect(got.shaped.segments == [SkipSegment(.intro, 30_000, 119_000), SkipSegment(.outro, 1_320_000, 1_410_000)])
        #expect(!got.titled.failed)
    }
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func mark() { lock.lock(); flag = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}
