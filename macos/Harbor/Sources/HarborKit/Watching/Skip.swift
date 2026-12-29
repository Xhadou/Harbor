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

/// The shortest rest of an opening or a recap still worth a skip.
private let worthMs = 5_000

/// Whether a segment is worth offering, or skipping by itself, from here: not with only a moment of an opening
/// left, which would come and go before it is read. One already `offered` stays until the segment ends.
public func worthSkipping(_ s: SkipSegment, positionMs: Int, offered: Bool) -> Bool {
    s.kind == .outro || offered || s.endMs - positionMs >= min(worthMs, (s.endMs - s.startMs) / 2)
}

/// New times beside those the viewer has already met: what was offered or skipped keeps its times for the rest of
/// the playback, so the button never jumps, and an opening just skipped isn't skipped again under other times.
public func keeping(_ met: [SkipSegment], in merged: [SkipSegment]) -> [SkipSegment] {
    if met.isEmpty { return merged }
    return (met + merged.filter { m in !met.contains { Kind($0) == Kind(m) || $0.overlaps(m) } }).sorted { $0.startMs < $1.startMs }
}

/// Where segments come from. Only the file's own titled chapters are sure to fit it.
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

    /// What a claim of its weighs when the answer itself doesn't say.
    fileprivate var usual: Double {
        switch self {
        case .chapters: SkipWeight.titled
        case .aniSkip: SkipWeight.aniSkip
        case .skipDb: SkipWeight.skipDb * 0.9
        case .theIntroDb: SkipWeight.theIntroDb
        case .introDbApp: SkipWeight.introDbApp
        case .chapterShapes: SkipWeight.shape
        }
    }

    /// The most a claim of its can weigh: what may still come from one that hasn't answered.
    fileprivate var most: Double {
        switch self {
        case .skipDb: SkipWeight.skipDb
        case .introDbApp: SkipWeight.introDbAppTwice
        case .chapterShapes: SkipWeight.themeShape
        default: usual
        }
    }

    public static func < (a: SkipSource, b: SkipSource) -> Bool { a.rawValue < b.rawValue }
}

/// How far a claim is trusted, set by the services' answers for some 300 episodes: any two of them that agree
/// outweigh one that stands alone, however good.
enum SkipWeight {
    /// The file's own word: nothing outweighs it.
    static let titled = 100.0
    static let aniSkip = 0.75
    /// SkipDB, times its own confidence; the second when it doesn't know what length its times are for.
    static let skipDb = 0.8, skipDbAgnostic = 0.6
    /// These never see the file's length. IntroDB.app tells how many sent the same.
    static let theIntroDb = 0.4, introDbApp = 0.37, introDbAppTwice = 0.5
    /// Untitled chapters: one as long as a theme likely is it, any other is a guess.
    static let shape = 0.3, themeShape = 0.5
    /// Less than this is better not shown than wrong.
    static let least = 0.25
    /// A service that knows the times to be for this very length.
    static let sure = 0.6

    private static let aniSkipFar = 0.15
    /// Two copies of one release differ by no more.
    static let sameLengthMs = 3_000

    /// AniSkip, by how far the length its times were sent in for is from the file's: whole up to 3 s, next to
    /// nothing from 10 s on.
    static func aniSkip(offMs: Int) -> Double { max(aniSkipFar, aniSkip - (aniSkip - aniSkipFar) * max(0, Double(offMs - sameLengthMs) / 7_000)) }

    /// An anime's opening and ending run a minute and a half.
    static func chapter(_ s: SkipSegment) -> Double { (80_000...100_000).contains(s.endMs - s.startMs) ? themeShape : shape }
}

/// What a source says of one segment, and how far that is trusted; nil: as the source usually is.
public struct SkipClaim: Hashable, Sendable {
    public var segment: SkipSegment
    public var weight: Double?
    /// The file's length was held against the one the times were taken from.
    public var checked: Bool?

    public init(_ segment: SkipSegment, weight: Double? = nil, checked: Bool? = nil) { self.segment = segment; self.weight = weight; self.checked = checked }
}

/// One source's answer: its segments, the kinds it found out of range for this file's length, or that it failed.
public struct SourceAnswer: Hashable, Sendable {
    public var claims: [SkipClaim] = []
    public var outOfRange: Set<SkipKind> = []
    /// Times known to be another release's, whose length is far from this file's.
    public var elsewhere: [SkipSegment] = []
    public var failed = false

    public var segments: [SkipSegment] { claims.map(\.segment) }

    public init(_ segments: [SkipSegment] = [], outOfRange: Set<SkipKind> = [], failed: Bool = false) {
        self.init(claims: segments.map { SkipClaim($0) }, outOfRange: outOfRange, failed: failed)
    }

    public init(claims: [SkipClaim], outOfRange: Set<SkipKind> = [], elsewhere: [SkipSegment] = [], failed: Bool = false) {
        self.claims = claims; self.outOfRange = outOfRange; self.elsewhere = elsewhere; self.failed = failed
    }

    public static let failed = SourceAnswer(failed: true)
}

private let agreeMs = 5_000
/// Where credits begin is a matter of taste: over the last scene, or once it is dark.
private let creditsAgreeMs = 15_000

private struct Claim {
    let source: SkipSource, segment: SkipSegment, weight: Double, checked: Bool
}

/// Claims of different sources that agree on one timing: they add up, and the strongest gives the times.
private struct Agreement {
    let members: [Claim]
    var best: Claim { members[0] }
    var segment: SkipSegment { best.segment }
    var weight: Double { members.reduce(0) { $0 + $1.weight } }

    /// The one around `centre`: each source backs it once, with its strongest claim.
    init(around centre: Claim, _ all: [Claim]) {
        var backed = Set<SkipSource>()
        members = all.filter { $0.segment.backs(centre.segment) }.sorted(by: stronger).filter { backed.insert($0.source).inserted }
    }
}

private func stronger(_ a: Claim, _ b: Claim) -> Bool {
    // One source, two intros: the longer is the opening, not a card before it.
    (-a.weight, a.source.rawValue, a.segment.startMs - a.segment.endMs) < (-b.weight, b.source.rawValue, b.segment.startMs - b.segment.endMs)
}

/// One segment per kind: the timing with the most weight behind it, unless that is too little to
/// trust, or it overlaps a weightier one of another kind. A preview is kept apart from the credits:
/// one never takes the other's place. Times never held against the file's length (TheIntroDB's,
/// IntroDB.app's, some of SkipDB's) are left out for a kind SkipDB finds out of range, and where they
/// are the ones AniSkip has for another release or run into a segment that is sure. While sources are `pending`, only what they could
/// no longer change is given: a weaker answer skipped early would be skipped again when the better
/// one came with other times.
public func mergeSources(_ answers: [SkipSource: SourceAnswer], durationMs: Int, pending: Set<SkipSource> = []) -> [SkipSegment] {
    let vetoed = durationMs > 0 ? (answers[.skipDb]?.outOfRange ?? []) : []
    let claimed = SkipSource.allCases.flatMap { source in
        (answers[source]?.claims ?? []).compactMap { c -> Claim? in
            guard let s = usable(c.segment, durationMs: durationMs) else { return nil }
            let usual = source == .chapterShapes ? SkipWeight.chapter(s) : source.usual
            return Claim(source: source, segment: s, weight: c.weight ?? usual, checked: c.checked ?? source.knowsLength)
        }
    }
    let elsewhere = (answers[.aniSkip]?.elsewhere ?? []).filter { e in !claimed.contains { $0.checked && $0.segment.agrees(e) } }
    let own = claimed.filter { $0.source == .aniSkip }
    // One that tells another release's times for one kind, and this one's for none, tells them for all.
    let foreign = Set(claimed.filter { c in !c.checked && elsewhere.contains(where: c.segment.agrees) }.map(\.source))
        .filter { s in !claimed.contains { c in c.source == s && own.contains { $0.segment.agrees(c.segment) } } }
    // What stands for certain in this file: an opening can't begin in the middle of its recap.
    let sure = claimed.filter { $0.checked && $0.weight >= SkipWeight.sure }.map(\.segment)
    let all = claimed.filter { c in
        if c.checked { return true }
        if vetoed.contains(c.segment.kind) || foreign.contains(c.source) || elsewhere.contains(where: c.segment.agrees) { return false }
        return !sure.contains { $0.kind != c.segment.kind && min($0.endMs, c.segment.endMs) - max($0.startMs, c.segment.startMs) > agreeMs }
    }
    let agreements = all.map { Agreement(around: $0, all) }
        // The credits come before a preview they run into.
        .sorted { a, b in
            if a.segment.preview != b.segment.preview { return b.segment.preview }
            return a.weight != b.weight ? a.weight > b.weight : stronger(a.best, b.best)
        }

    /// Nothing the pending ones may say, even all together, makes another timing the weightier.
    func settled(_ a: Agreement) -> Bool {
        if pending.isEmpty { return true }
        if pending.contains(.chapters) { return false }
        // These two may still strike out what was never held against the length.
        let struck = !pending.isDisjoint(with: [.skipDb, .aniSkip])
        let kept = a.members.filter { $0.checked || !struck }.reduce(0) { $0 + $1.weight }
        let rival = agreements.first { Kind($0.segment) == Kind(a.segment) ? !$0.segment.backs(a.segment) : $0.segment.overlaps(a.segment) && !$0.segment.preview }
        return kept > (rival?.weight ?? 0) + pending.reduce(0) { $0 + $1.most }
    }

    var merged: [SkipSegment] = []
    var decided = Set<Kind>()
    for a in agreements where a.weight >= SkipWeight.least && decided.insert(Kind(a.segment)).inserted && settled(a) {
        var s = a.segment
        // A recap runs into the intro: times are rounded, so they may cross by a moment.
        for m in merged where m.kind != s.kind && m.overlaps(s) {
            if (0...1_000).contains(m.endMs - s.startMs) { s.startMs = m.endMs } else if (0...1_000).contains(s.endMs - m.startMs) { s.endMs = m.startMs }
        }
        if s.endMs > s.startMs, !merged.contains(where: { $0.overlaps(s) }) { merged.append(s) }
    }
    return merged.sorted { $0.startMs < $1.startMs }
}

private struct Kind: Hashable {
    let kind: SkipKind, preview: Bool
    init(_ s: SkipSegment) { kind = s.kind; preview = s.preview }
}

private let endSlackMs = 5_000

/// Credits that run to the end of the file, or within a few seconds of it.
public func runsToEnd(_ s: SkipSegment, durationMs: Int) -> Bool {
    s.kind == .outro && durationMs > 0 && s.endMs >= durationMs - endSlackMs
}

/// Skipping credits goes on to the next episode only when nothing follows them; else it lands where they end.
public func skipsToNext(_ s: SkipSegment, durationMs: Int, hasNext: Bool) -> Bool { hasNext && runsToEnd(s, durationMs: durationMs) }

/// Within the video, 2 s to 6 min long, and where its kind belongs: an intro starts in the first half, a recap
/// in the first quarter, credits in the last third. Services mix the names up, so what stands elsewhere is
/// dropped, not taken for the other kind. Credits that run to the end may be longer, but only from the last
/// quarter on: an open-ended timing from another cut stretched over a longer file would otherwise take a scene
/// for credits.
public func usableSegments(_ segments: [SkipSegment], durationMs: Int) -> [SkipSegment] { segments.compactMap { usable($0, durationMs: durationMs) } }

private func usable(_ segment: SkipSegment, durationMs: Int) -> SkipSegment? {
    if durationMs <= 0 { return segment }
    var s = segment
    s.endMs = min(s.endMs, durationMs)
    let len = s.endMs - s.startMs
    guard len >= 2_000, len <= 360_000 || (runsToEnd(s, durationMs: durationMs) && s.startMs >= durationMs * 3 / 4) else { return nil }
    let belongs = switch s.kind {
    case .intro: s.startMs < durationMs / 2
    case .recap: s.startMs < durationMs / 4
    case .outro: s.startMs >= durationMs * 2 / 3
    }
    return belongs ? s : nil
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
    func overlaps(_ o: SkipSegment) -> Bool { startMs < o.endMs && o.startMs < endMs }
    func agrees(_ o: SkipSegment) -> Bool { agrees(o, begins: agreeMs) }
    private func agrees(_ o: SkipSegment, begins ms: Int) -> Bool { Kind(self) == Kind(o) && abs(startMs - o.startMs) <= ms && abs(endMs - o.endMs) <= agreeMs }
    /// Close enough to count for one another.
    func backs(_ o: SkipSegment) -> Bool { agrees(o, begins: kind == .outro && !preview ? creditsAgreeMs : agreeMs) }
    func sameAs(_ o: SkipSegment) -> Bool { kind == o.kind && preview == o.preview && overlaps(o) }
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
/// holds the rest back no longer than `patience`; its answer still counts when it comes.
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
            claims: fields.compactMap { field, kind in
                msSegment(s[field], kind, minConfidence: 0.35).map { found in
                    var seg = found
                    seg.preview = field == "preview"
                    // "agnostic": it doesn't know what length the times are for.
                    let checked = ["exact", "shifted"].contains(match(s[field]))
                    let base = checked ? SkipWeight.skipDb : SkipWeight.skipDbAgnostic
                    return SkipClaim(seg, weight: base * min(1, num(s[field]?.object, "confidence") ?? 1), checked: checked)
                }
            },
            // A preview out of range says nothing about the credits.
            outOfRange: Set(fields.filter { $0.0 != "preview" && match(s[$0.0]) == "out-of-range" }.map(\.1))
        )
    }

    public static func introDbAppAnswer(_ body: JSON?) -> SourceAnswer {
        guard let o = body?.object else { return SourceAnswer() }
        let fields: [(String, SkipKind)] = [("intro", .intro), ("recap", .recap), ("outro", .outro)]
        return SourceAnswer(claims: fields.compactMap { field, kind in
            msSegment(o[field], kind).map { SkipClaim($0, weight: (num(o[field]?.object, "submission_count") ?? 1) > 1 ? SkipWeight.introDbAppTwice : SkipWeight.introDbApp) }
        })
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

    /// AniSkip's skip times for one episode. It gives times sent in for a length within about 20 s of the one
    /// asked for, and another release of the same episode is often no further off: the nearer, the more they weigh.
    /// `any`: what it says asked without a length. Its times for one further off than that are another release's.
    public static func aniSkipAnswer(_ body: JSON?, any: JSON? = nil, durationMs: Int) -> SourceAnswer {
        SourceAnswer(
            claims: aniSkipTimes(body).map { t in
                SkipClaim(t.segment, weight: SkipWeight.aniSkip(offMs: t.lengthMs.map { abs($0 - durationMs) } ?? .max))
            },
            elsewhere: aniSkipTimes(any).filter { t in t.lengthMs.map { abs($0 - durationMs) > aniSkipReachMs } ?? false }.map(\.segment)
        )
    }

    private static func aniSkipTimes(_ body: JSON?) -> [(segment: SkipSegment, lengthMs: Int?)] {
        guard let o = body?.object, o["found"]?.looseBool == true else { return [] }
        let found: [(segment: SkipSegment, lengthMs: Int?)] = (o.array("results") ?? []).compactMap { r in
            guard let ro = r.object else { return nil }
            let iv = ro.object("interval")
            guard let start = num(iv, "startTime"), let end = num(iv, "endTime"), end > start else { return nil }
            let kind: SkipKind = switch ro.text("skipType") {
            case "ed", "mixed-ed": .outro
            case "recap": .recap
            default: .intro
            }
            return (SkipSegment(kind, Int(kotlin: start * 1000), Int(kotlin: end * 1000)), num(ro, "episodeLength").map { Int(kotlin: $0 * 1000) })
        }
        return found.sorted { $0.segment.startMs < $1.segment.startMs }
    }

    private static let aniSkipReachMs = 20_000

    /// Whether all its times were sent in for a file of this length; else it may have better ones for it.
    static func aniSkipFits(_ body: JSON?, durationMs: Int) -> Bool {
        body?["found"]?.looseBool != true || aniSkipTimes(body).allSatisfy { t in t.lengthMs.map { abs($0 - durationMs) <= SkipWeight.sameLengthMs } ?? false }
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
