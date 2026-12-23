import Foundation
import Synchronization

// Intros, recaps and credits to skip: the file's own titled chapters (Chapters.swift), then the
// same public services the Mac asks (src/lib/skip-intro): AniSkip for Kitsu anime, SkipDB,
// TheIntroDB and IntroDB.app by IMDb id. The Mac's ad source needs its own fingerprints,
// which the TV doesn't have. Asking the services is left to the caller; what each answer means is here.

public enum SkipKind: String, Hashable, Sendable, CaseIterable {
    case intro = "Intro", recap = "Recap", outro = "Outro"

    /// Kotlin's enum name, which keys a skip.
    public var name: String { rawValue }

    public var label: String {
        switch self {
        case .intro: "Skip intro"
        case .recap: "Skip recap"
        case .outro: "Skip credits"
        }
    }
}

/// `preview` marks a next-episode preview after the credits: skipped like credits, but never standing in for them.
public struct SkipSegment: Hashable, Sendable {
    public var kind: SkipKind
    public var startMs: Int
    public var endMs: Int
    public var preview: Bool = false

    public init(_ kind: SkipKind, _ startMs: Int, _ endMs: Int, preview: Bool = false) {
        self.kind = kind; self.startMs = startMs; self.endMs = endMs; self.preview = preview
    }

    /// What a skip is remembered by for the rest of the playback, whichever merge it came from.
    public var key: String { "\(kind.name):\(startMs):\(endMs)" }
}

/// The profile's skip settings from its Mac (Settings > Player); the Mac's defaults otherwise.
public struct SkipSettings: Hashable, Sendable {
    public var autoIntro = false
    public var autoRecap = false
    public var autoOutro = false
    public var showButton = true
    /// Seconds the button stays; 0: for the whole segment.
    public var hideAfterSec = 0

    public init(autoIntro: Bool = false, autoRecap: Bool = false, autoOutro: Bool = false, showButton: Bool = true, hideAfterSec: Int = 0) {
        self.autoIntro = autoIntro; self.autoRecap = autoRecap; self.autoOutro = autoOutro
        self.showButton = showButton; self.hideAfterSec = hideAfterSec
    }

    public func auto(_ kind: SkipKind) -> Bool {
        switch kind {
        case .intro: autoIntro
        case .recap: autoRecap
        case .outro: autoOutro
        }
    }

    public init(settings: JSON.Object?) {
        guard let settings else { self.init(); return }
        func flag(_ k: String, _ d: Bool) -> Bool { settings[k]?.looseBool ?? d }
        self.init(
            autoIntro: flag("autoSkipIntro", false), autoRecap: flag("autoSkipRecap", false), autoOutro: flag("autoSkipOutro", false),
            showButton: flag("showSkipButton", true),
            hideAfterSec: max(settings["skipButtonHideSec"]?.looseDouble.map { Int(kotlinInt: $0) } ?? 0, 0)
        )
    }
}

/// The segment playing now; it ends a little early, as the Mac's does, so a skip never lands short.
public func activeSegment(_ segments: [SkipSegment], positionMs: Int) -> SkipSegment? {
    segments.first { positionMs >= $0.startMs && positionMs < $0.endMs - 750 }
}

/// Where segments come from, best first. Only the file's own titled chapters are sure to fit it.
public enum SkipSource: Int, Hashable, Sendable, CaseIterable, Comparable {
    case chapters, aniSkip, skipDb, theIntroDb, introDbApp
    /// Untitled chapters taken for themes by their place and length: the file's own times, but a guess.
    case chapterShapes

    public var knowsLength: Bool {
        switch self {
        case .chapters, .aniSkip, .skipDb, .chapterShapes: true
        case .theIntroDb, .introDbApp: false
        }
    }

    public static func < (a: SkipSource, b: SkipSource) -> Bool { a.rawValue < b.rawValue }
}

/// One source's answer: its segments, the kinds it found out of range for this file's length, or that it failed.
public struct SourceAnswer: Hashable, Sendable {
    public var segments: [SkipSegment] = []
    public var outOfRange: Set<SkipKind> = []
    public var failed = false

    public init(_ segments: [SkipSegment] = [], outOfRange: Set<SkipKind> = [], failed: Bool = false) {
        self.segments = segments; self.outOfRange = outOfRange; self.failed = failed
    }

    public static let failed = SourceAnswer(failed: true)
}

private let agreeMs = 5_000

/// Whether two other sources agree on a different timing for this kind while none backs `s`, as the
/// Mac's merge has it. The file's own titled chapters are never outvoted.
private func outvoted(_ source: SkipSource, _ s: SkipSegment, _ all: [(SkipSource, SkipSegment)]) -> Bool {
    func agree(_ a: (SkipSource, SkipSegment), _ b: (SkipSource, SkipSegment)) -> Bool {
        a.0 != b.0 && a.1.kind == b.1.kind && a.1.preview == b.1.preview
            && abs(a.1.startMs - b.1.startMs) <= agreeMs && abs(a.1.endMs - b.1.endMs) <= agreeMs
    }
    let own = (source, s)
    if source == .chapters || all.contains(where: { agree(own, $0) }) { return false }
    return all.contains { o in o.0 != source && o.1.kind == s.kind && o.1.preview == s.preview && all.contains { agree(o, $0) } }
}

/// One segment per kind, from the best source that has a usable one; a lower source never adds a
/// second of a kind, nor one overlapping what a better source gave. A preview is kept apart from
/// the credits: one never takes the other's place. TheIntroDB and IntroDB.app can't check the
/// file's length, so a kind SkipDB finds out of range is left out of theirs. Nothing below a
/// source still `pending` is taken: a weaker answer skipped early would be skipped again when the
/// better one came with other times. A timing two others contradict together is passed over.
public func mergeSources(_ answers: [SkipSource: SourceAnswer], durationMs: Int, pending: Set<SkipSource> = []) -> [SkipSegment] {
    let vetoed = durationMs > 0 ? (answers[.skipDb]?.outOfRange ?? []) : []
    var usable: [SkipSource: [SkipSegment]] = [:]
    var all: [(SkipSource, SkipSegment)] = []
    for source in SkipSource.allCases {
        let list = usableSegments(answers[source]?.segments ?? [], durationMs: durationMs).filter { source.knowsLength || !vetoed.contains($0.kind) }
        usable[source] = list
        all += list.map { (source, $0) }
    }
    var merged: [SkipSegment] = []
    for source in SkipSource.allCases {
        if pending.contains(source) { break }
        let taken = Set(merged.map { Kind($0.kind, $0.preview) })
        for s in usable[source]! {
            if taken.contains(Kind(s.kind, s.preview)) || outvoted(source, s, all) { continue }
            if merged.contains(where: { s.startMs < $0.endMs && s.endMs > $0.startMs }) { continue }
            merged.append(s)
        }
    }
    return merged.sorted { $0.startMs < $1.startMs }
}

private struct Kind: Hashable {
    let kind: SkipKind, preview: Bool
    init(_ kind: SkipKind, _ preview: Bool) { self.kind = kind; self.preview = preview }
}

private let endSlackMs = 5_000

/// Credits that run to the end of the file, or within a few seconds of it.
public func runsToEnd(_ s: SkipSegment, durationMs: Int) -> Bool {
    s.kind == .outro && durationMs > 0 && s.endMs >= durationMs - endSlackMs
}

/// Skipping credits goes on to the next episode only when nothing follows them; else it lands where they end.
public func skipsToNext(_ s: SkipSegment, durationMs: Int, hasNext: Bool) -> Bool { hasNext && runsToEnd(s, durationMs: durationMs) }

/// Within the video, 2 s to 6 min long, and credits only in its second half. Credits that run to
/// the end may be longer, but only from the last quarter on: an open-ended timing from another cut
/// stretched over a longer file would otherwise take a scene for credits.
public func usableSegments(_ segments: [SkipSegment], durationMs: Int) -> [SkipSegment] {
    if durationMs <= 0 { return segments }
    return segments.filter { $0.startMs < durationMs }
        .map { var s = $0; if s.endMs > durationMs { s.endMs = durationMs }; return s }
        .filter { s in
            let len = s.endMs - s.startMs
            return len >= 2_000 && (len <= 360_000 || (runsToEnd(s, durationMs: durationMs) && s.startMs >= durationMs * 3 / 4))
        }
        .filter { $0.kind != .outro || $0.startMs >= durationMs / 2 }
}

/// The segments auto-skipped in this playback.
public struct SkippedSegments: Sendable {
    private var keys = Set<String>()
    private var undone: [SkipSegment] = []

    public init() {}

    /// True the first time only, and never for one the viewer went back to.
    public mutating func first(_ s: SkipSegment) -> Bool { !contains(s) && keys.insert(s.key).inserted }

    public func contains(_ s: SkipSegment) -> Bool { keys.contains(s.key) || undone.contains { $0.sameAs(s) } }

    /// The viewer took the skip back: from now on the segment only offers its button, under any source's times.
    public mutating func undo(_ s: SkipSegment) { undone.append(s) }
}

private extension SkipSegment {
    func sameAs(_ o: SkipSegment) -> Bool { kind == o.kind && preview == o.preview && startMs < o.endMs && o.startMs < endMs }
}

/// How long "Undo skip" stays.
public let undoSkipMs = 4_000

/// A skip that can be taken back: what was jumped, and where the viewer was.
public struct SkipUndo: Hashable, Sendable {
    public var segments: [SkipSegment]
    public var backToMs: Int

    public init(_ segments: [SkipSegment], backToMs: Int) { self.segments = segments; self.backToMs = backToMs }
}

/// A second skip this soon after the first landed is the same jump.
private let chainedMs = 1_500

/// The undo after skipping `s` from `fromMs`. A skip that runs straight into the next one (a recap,
/// then the intro) while the last could still be taken back is one jump to the viewer, so its undo
/// goes back to before both.
public func undoAfter(_ s: SkipSegment, fromMs: Int, showing: SkipUndo?) -> SkipUndo {
    if let showing, (0...chainedMs).contains(fromMs - showing.segments.last!.endMs) {
        return SkipUndo(showing.segments + [s], backToMs: showing.backToMs)
    }
    return SkipUndo([s], backToMs: fromMs)
}

/// The button shows unless the kind is skipped by itself; seeking back into a skipped one brings it.
public func skipButtonWanted(_ s: SkipSegment, settings: SkipSettings, skipped: SkippedSegments) -> Bool {
    settings.showButton && (!settings.auto(s.kind) || skipped.contains(s))
}

/// What the sources have said so far, kept for the session only when none failed.
public final class SkipCache: Sendable {
    private let values = Mutex<[String: [SkipSegment]]>([:])

    public init() {}

    public subscript(key: String) -> [SkipSegment]? {
        get { values.withLock { $0[key] } }
        set { values.withLock { $0[key] = newValue } }
    }
}

/// A type rather than a tuple: optimised (Swift 6.4), a tuple handed back by a child task lost its
/// source, and every answer passed for the first one's. `swift test -c release` catches it.
private struct Arrival: Sendable {
    /// Nil: the ones still being asked have had their time.
    let source: SkipSource?
    let answer: SourceAnswer
}

/// Asks every source at once and sends the merge again as each answers, so a recap at 0:00 needn't
/// wait for the slowest. Kept for the session only when no source failed: one that did is asked
/// again next time. Leaving the stream early cancels the sources still being asked. One that hangs
/// holds the weaker ones back no longer than `patience`; its answer still counts when it comes.
public func lookUp(
    key: String,
    cache: SkipCache,
    durationMs: Int,
    patience: Duration = .seconds(8),
    asks: @escaping @Sendable () -> [SkipSource: @Sendable () async throws -> SourceAnswer]
) -> AsyncStream<[SkipSegment]> {
    AsyncStream { continuation in
        let work = Task {
            if let hit = cache[key] {
                continuation.yield(hit)
                continuation.finish()
                return
            }
            let sources = asks()
            var answers: [SkipSource: SourceAnswer] = [:]
            var last: [SkipSegment]?, late = false
            await withTaskGroup(of: Arrival.self) { group in
                for (source, ask) in sources {
                    group.addTask {
                        do { return Arrival(source: source, answer: try await ask()) } catch { return Arrival(source: source, answer: .failed) }
                    }
                }
                if !sources.isEmpty { group.addTask { try? await Task.sleep(for: patience); return Arrival(source: nil, answer: SourceAnswer()) } }
                for await arrival in group {
                    if Task.isCancelled { break }
                    if let source = arrival.source { answers[source] = arrival.answer } else { late = true }
                    let merged = mergeSources(answers, durationMs: durationMs, pending: late ? [] : Set(sources.keys).subtracting(answers.keys))
                    // Only a change is sent.
                    if merged != last { last = merged; continuation.yield(merged) }
                    if answers.count == sources.count { break }
                }
                group.cancelAll()
            }
            if !Task.isCancelled, !answers.values.contains(where: \.failed) { cache[key] = mergeSources(answers, durationMs: durationMs) }
            continuation.finish()
        }
        continuation.onTermination = { _ in work.cancel() }
    }
}

/// What the services send, and what to ask them. Nothing here fetches.
public enum SkipTimes {
    /// What a cached merge is kept under: the video and the file's length in whole seconds.
    public static func cacheKey(videoId: String, durationMs: Int) -> String { "\(videoId)|\(durationMs / 1000)" }

    private static func num(_ o: JSON.Object?, _ k: String) -> Double? { o?[k]?.looseDouble }

    private static func match(_ raw: JSON?) -> String? { raw?["match"]?.text }

    /// `{start_ms, end_ms}`: SkipDB and IntroDB.app.
    private static func msSegment(_ raw: JSON?, _ kind: SkipKind, minConfidence: Double = 0) -> SkipSegment? {
        guard let o = raw?.object else { return nil }
        if match(raw) == "out-of-range" { return nil }
        if let c = num(o, "confidence"), c < minConfidence { return nil }
        // SkipDB moves a segment by the whole length difference, as if the file were cut at its start;
        // most differ at the end, so its own shift is undone.
        let shift = o["adjusted"]?.looseBool == true ? (num(o, "offset_ms") ?? 0) : 0
        guard let s = num(o, "start_ms"), let e = num(o, "end_ms") else { return nil }
        let start = s - shift, end = e - shift
        return end > start ? SkipSegment(kind, Int(kotlin: start), Int(kotlin: end)) : nil
    }

    /// SkipDB's timings, its own shift undone, and the kinds whose length it found out of range.
    public static func skipDbAnswer(_ body: JSON?) -> SourceAnswer {
        guard let s = body?["segments"]?.object else { return SourceAnswer() }
        let fields: [(String, SkipKind)] = [("intro", .intro), ("recap", .recap), ("outro", .outro), ("preview", .outro)]
        return SourceAnswer(
            fields.compactMap { field, kind in
                msSegment(s[field], kind, minConfidence: 0.35).map { var seg = $0; seg.preview = field == "preview"; return seg }
            },
            // A preview out of range says nothing about the credits.
            outOfRange: Set(fields.filter { $0.0 != "preview" && match(s[$0.0]) == "out-of-range" }.map(\.1))
        )
    }

    public static func introDbAppAnswer(_ body: JSON?) -> SourceAnswer {
        guard let o = body?.object else { return SourceAnswer() }
        return SourceAnswer([msSegment(o["intro"], .intro), msSegment(o["recap"], .recap), msSegment(o["outro"], .outro)].compactMap { $0 })
    }

    /// Lists of `{start_ms, end_ms}`; a missing start is the beginning and a missing end the video's end.
    public static func theIntroDbAnswer(_ body: JSON?, durationMs: Int) -> SourceAnswer {
        guard let o = body?.object else { return SourceAnswer() }
        func spans(_ field: String, _ kind: SkipKind) -> [SkipSegment] {
            (o[field]?.array ?? []).compactMap { e in
                guard let s = e.object else { return nil }
                let start = num(s, "start_ms") ?? 0
                guard let end = num(s, "end_ms") ?? (durationMs > 0 ? Double(durationMs) : nil) else { return nil }
                return end > start ? SkipSegment(kind, Int(kotlin: start), Int(kotlin: end)) : nil
            }
        }
        return SourceAnswer(
            spans("intro", .intro) + spans("recap", .recap) + spans("credits", .outro)
                + spans("preview", .outro).map { var s = $0; s.preview = true; return s }
        )
    }

    /// The MyAnimeList id in Kitsu's mappings of an anime.
    public static func malId(inKitsuMappings body: JSON?) -> Int? {
        for d in body?["data"]?.array ?? [] {
            let a = d["attributes"]?.object
            if a?.text("externalSite") == "myanimelist/anime", let id = a?["externalId"]?.looseInt { return id }
        }
        return nil
    }

    /// AniSkip's skip times for one episode.
    public static func aniSkipAnswer(_ body: JSON?) -> SourceAnswer {
        guard let o = body?.object, o["found"]?.looseBool == true else { return SourceAnswer() }
        let found: [SkipSegment] = (o.array("results") ?? []).compactMap { r in
            guard let ro = r.object else { return nil }
            let iv = ro.object("interval")
            guard let start = num(iv, "startTime"), let end = num(iv, "endTime") else { return nil }
            let kind: SkipKind = switch ro.text("skipType") {
            case "ed", "mixed-ed": .outro
            case "recap": .recap
            default: .intro
            }
            return end > start ? SkipSegment(kind, Int(kotlin: start * 1000), Int(kotlin: end * 1000)) : nil
        }
        return SourceAnswer(found.sorted { $0.startMs < $1.startMs })
    }

    /// AniSkip matches times sent in for a length within about 20 s of the one asked for.
    static func aniSkipFits(_ body: JSON?, lengthSec: Int) -> Bool {
        guard let o = body?.object, o["found"]?.looseBool == true else { return true }
        return (o.array("results") ?? []).allSatisfy { num($0.object, "episodeLength").map { abs($0 - Double(lengthSec)) <= 19 } ?? false }
    }

    // MARK: Requests

    public static func skipDbURL(imdb: String, season: Int?, episode: Int?, durationSec: Int) -> String {
        var q = "imdb_id=\(imdb)"
        if let season, let episode { q += "&season=\(season)&episode=\(episode)" }
        if durationSec > 0 { q += "&duration=\(durationSec)" }
        return "https://api.skipdb.tv/api/segments?\(q)"
    }

    public static func introDbAppURL(imdb: String, season: Int, episode: Int) -> String {
        "https://api.introdb.app/segments?imdb_id=\(imdb)&season=\(season)&episode=\(episode)"
    }

    /// Without the length: the answer is the same, and what was asked before it was known serves then.
    public static func theIntroDbURL(_ p: SkipPlace) -> String {
        var q = p.tmdb.map { "tmdb_id=\($0)" } ?? "imdb_id=\(p.imdb ?? "")"
        if let season = p.season, let episode = p.episode { q += "&season=\(season)&episode=\(episode)" }
        return "https://api.theintrodb.org/v4/media?\(q)"
    }

    public static func kitsuMappingsURL(kitsu: Int) -> String { "https://kitsu.io/api/edge/anime/\(kitsu)/mappings" }

    public static func aniSkipURL(mal: Int, episode: Int, durationSec: Int) -> String {
        let types = ["op", "ed", "mixed-op", "mixed-ed", "recap"].map { "types=\($0)" }.joined(separator: "&")
        return "https://api.aniskip.com/v2/skip-times/\(mal)/\(episode)?\(types)&episodeLength=\(durationSec)"
    }
}
