import Foundation

/// A subtitle inside the film, whose times are the film's own, used to time another (autosync/embedded-reference.ts,
/// embedded-extraction.ts and embedded-timing-reference.ts).
public enum SyncReference {
    /// One of the film's own tracks, as the player lists it.
    public struct Track: Sendable {
        public var lang, codec, label: String?
        public var forced: Bool
        public init(lang: String?, codec: String?, label: String?, forced: Bool) { self.lang = lang; self.codec = codec; self.label = label; self.forced = forced }
    }

    public struct Fit: Equatable, Sendable {
        public var transform: SyncTransform
        public var lines: Int
        public var heldOut: Int
        public var regions: Int
        public var median, p90: Double
        /// What it moves the lines by, at most.
        public var change: Double
        public var strong = false
        /// It holds for the scene being watched, not the whole film.
        public var sceneOnly = false
        public var aligned: Bool { change < 0.25 }
    }

    /// Lines from one stretch of the film.
    public struct Region: Sendable {
        public var span: SyncSpan
        public var cues: [SubCue]

        /// From ffmpeg's excerpt, whose times may count from the excerpt's start.
        public init(_ span: SyncSpan, srt: String, absolute: Bool) {
            self.span = span
            let base = absolute ? 0 : span.start
            cues = SubtitleFile.cues(srt, format: .srt).map { SubCue(start: $0.start + base, end: $0.end + base, text: $0.text) }
                .filter { $0.end > $0.start && $0.start >= span.start && $0.start < span.start + span.length }
        }

        public init(_ span: SyncSpan, _ cues: [SubCue]) { self.span = span; self.cues = cues }
    }

    private static let notDialogue = JSRegex(#"forced|signs?(?:\s*&\s*|\s+and\s+)songs?|commentary|lyrics"#)
    private static let picture = JSRegex(#"pgs|dvd[_ -]?sub|dvb[_ -]?sub|vobsub|bitmap|image"#), written = JSRegex(#"subrip|srt|ass|ssa|webvtt|mov_text|tx3g|text"#)

    /// Which of the film's tracks to go by, as its place among them. In the same language if there is one.
    public static func choose(_ tracks: [Track], for lang: String?, anyLanguage: Bool) -> Int? {
        let want = SubLang.normalize(lang)
        guard !want.isEmpty, want != "und" else { return nil }
        var other: Int?
        for (i, t) in tracks.enumerated() {
            let l = SubLang.normalize(t.lang), codec = JS.lowercased(t.codec ?? "")
            guard anyLanguage || l == want, !l.isEmpty, l != "und", !t.forced, !notDialogue.test(JS.lowercased(t.label ?? "")), !picture.test(codec), written.test(codec) else { continue }
            if l == want { return i }
            other = other ?? i
        }
        return other
    }

    /// Where to read it: the scene being watched and two far from it.
    public static func windows(_ duration: Double, focus: Double?) -> [SyncSpan] {
        guard duration.isFinite, duration >= 300 else { return [] }
        var centers = [0.1, 0.48, 0.84].map { duration * $0 }
        if let focus, focus.isFinite, (0...duration).contains(focus) {
            centers[centers.indices.min { abs(centers[$0] - focus) < abs(centers[$1] - focus) }!] = focus
        }
        return centers.map { SyncSpan(start: min(duration - 90, max(0, $0 - 45)), length: 90) }
    }

    /// Whether what was read is enough to compare by.
    public static func isUsable(_ regions: [Region], lang: String?) -> Bool {
        regions.reduce(0) { $0 + $1.cues.count { SyncWords.dialogue($0.text, lang) != nil } } >= 4
    }

    /// The film's correction by the same lines in both.
    public static func fit(_ cues: [SubCue], _ regions: [Region], lang: String?, duration: Double, focus: Double) -> Fit? {
        let all = whole(cues, regions.map(\.cues), lang, duration), here = scene(cues, regions.map(\.cues), lang, focus)
        guard let here else { return all }
        guard let all else { return here }
        // A drift can fit two far scenes and say nothing true of this one.
        let (offset, ratio) = all.transform.lead
        return abs(offset + (ratio - 1) * focus - here.transform.lead.offset) > 0.75 ? here : all
    }

    /// Without the stretches the film gave twice: some servers seek badly and answer with the same part.
    static func distinct(_ cues: [SubCue], _ windows: [[SubCue]], _ lang: String?) -> [[SubCue]] {
        struct Rank { var text: Set<String>; var plausible: Int; var error: Double }
        let ranks = windows.map { w -> Rank in
            let d = SyncWords.matches(cues, [w], lang).map { $0.target - $0.source }
            return Rank(text: Set(w.compactMap { SyncWords.dialogue($0.text, lang) }.filter { $0.length >= 10 }), plausible: d.count { abs($0) <= 90 },
                        error: d.isEmpty ? .infinity : d.reduce(0) { $0 + min(abs($1), 3600) } / Double(d.count))
        }
        var skip = Set<Int>()
        for i in ranks.indices {
            for j in ranks.indices where j > i {
                let a = ranks[i], b = ranks[j], less = min(a.text.count, b.text.count)
                guard less >= 4, Double(a.text.intersection(b.text).count) / Double(less) >= 0.8 else { continue }
                let first = a.plausible != b.plausible ? a.plausible > b.plausible : a.error != b.error ? a.error < b.error : a.text.count >= b.text.count
                skip.insert(first ? j : i)
            }
        }
        return windows.indices.filter { !skip.contains($0) && ranks[$0].plausible >= 4 }.map { windows[$0] }
    }

    private static func p90(_ sorted: [Double]) -> Double { sorted.isEmpty ? .infinity : sorted[Int((Double(sorted.count - 1) * 0.9).rounded(.down))] }

    static func whole(_ cues: [SubCue], _ regions: [[SubCue]], _ lang: String?, _ duration: Double) -> Fit? {
        guard cues.count >= 20, duration.isFinite, duration >= 300 else { return nil }
        let windows = distinct(cues, regions, lang)
        let anchors = SyncWords.matches(cues, windows, lang)
            .filter { $0.source.isFinite && $0.target.isFinite && (0...(duration + 120)).contains($0.source) && (0...(duration + 120)).contains($0.target) }
            .stableSorted({ $0.source })
        let good = Set(windows.indices.filter { r in anchors.count { $0.region == r } >= 4 }), three = good.count >= 3
        guard good.count >= 2, anchors.count >= (three ? 15 : 18), anchors.last!.source - anchors[0].source >= min(300, duration * 0.2) else { return nil }
        // Every fourth line is kept back to judge the rest by.
        let held = stride(from: 0, to: anchors.count, by: 4).map { anchors[$0] }, used = anchors.indices.filter { $0 % 4 != 0 }.map { anchors[$0] }
        guard used.count >= (three ? 11 : 12), held.count >= (three ? 4 : 5) else { return nil }
        var o = SyncFit.Options()
        o.pieces = 1; o.ratios = 0.95...1.05; o.affineSpan = 240; o.offset = 0.35; o.inlierFloor = 0.4
        guard let t = SyncFit(used.map { SyncAnchor($0.source, $0.target) }, o)?.transform else { return nil }
        let (offset, ratio) = t.lead
        guard offset.isFinite, abs(offset) <= 60, (0.95...1.05).contains(ratio) else { return nil }
        func off(_ m: SyncWords.Match) -> Double { abs(m.target - t(m.source)) }
        let errors = held.map(off).sorted(), median = SyncMath.median(errors), p = p90(errors)
        guard median <= 0.42, p <= 1.1 else { return nil }
        for r in good {
            let own = held.filter { $0.region == r }.map(off)
            if own.isEmpty || SyncMath.median(own) > 0.55 { return nil }
        }
        let change = anchors.map { abs(t($0.source) - $0.source) }.max()!
        var fit = Fit(transform: t, lines: anchors.count, heldOut: held.count, regions: good.count, median: median, p90: p, change: change)
        // Only a plain delay found by whole lines in several places is sure enough to apply.
        fit.strong = !fit.aligned && ratio == 1 && used.count >= 18 && anchors.count { !$0.grouped } >= 18 && median <= 0.2 && p <= 0.45
        return fit
    }

    static func scene(_ cues: [SubCue], _ regions: [[SubCue]], _ lang: String?, _ focus: Double) -> Fit? {
        guard focus.isFinite, focus >= 0, cues.count >= 20 else { return nil }
        let near = distinct(cues, regions, lang).filter { $0.contains { abs($0.start - focus) <= 55 } }.stableSorted({ abs(SyncMath.median($0.map(\.start)) - focus) })
        guard let window = near.first else { return nil }
        let anchors = SyncWords.matches(cues, [window], lang).filter { abs($0.target - focus) <= 55 && abs($0.target - $0.source) <= 90 }.stableSorted({ $0.source })
        guard anchors.count >= 6, anchors.last!.target - anchors[0].target >= 15 else { return nil }
        let deltas = anchors.map { $0.target - $0.source }, mid = SyncMath.median(deltas), spread = SyncMath.spread(deltas)
        guard spread <= 0.7 else { return nil }
        let near2 = deltas.filter { abs($0 - mid) <= max(0.75, spread * 3) }
        guard near2.count >= 6 else { return nil }
        let used = near2.indices.filter { $0 % 4 != 0 }.map { near2[$0] }, held = stride(from: 0, to: near2.count, by: 4).map { near2[$0] }
        guard used.count >= 4, held.count >= 2 else { return nil }
        let offset = SyncMath.median(used), errors = held.map { abs($0 - offset) }.sorted(), median = SyncMath.median(errors), p = p90(errors)
        guard median <= 0.45, p <= 0.9 else { return nil }
        return Fit(transform: .affine(offset: offset, ratio: 1), lines: near2.count, heldOut: held.count, regions: 1, median: median, p90: p, change: abs(offset), sceneOnly: true)
    }

    /// By when lines are shown, for a track in another language. Two places far apart have to agree.
    public static func timingFit(_ cues: [SubCue], _ regions: [Region], duration: Double) -> Fit? {
        let own = cues.filter { SyncWords.isDialogue($0.text) && $0.end >= $0.start }.map { $0.start...$0.end }
        var found: [(start: Double, end: Double, offset: Double)] = [], seen = Set<[String]>()
        for r in regions.stableSorted({ $0.span.start }) {
            let from = r.span.start, to = from + r.span.length
            guard !found.contains(where: { from < $0.end && to > $0.start }) else { continue }
            let lines = r.cues.filter { SyncWords.isDialogue($0.text) }
            // The same part of the film twice is one witness; its edges cut lines short.
            guard lines.count >= 6, seen.insert(lines.map { JS.trim($0.text) }).inserted, r.span.length - 30 >= 60 else { continue }
            if let o = SyncSpeech.sceneOffset(lines.map { $0.start...$0.end }, own, [SyncSpan(start: from + 15, length: r.span.length - 30)]) { found.append((from, to, o)) }
        }
        let offsets = found.map(\.offset)
        guard found.count >= 2, found.last!.start - found[0].start >= duration * 0.35, SyncMath.range(offsets) <= 0.5 else { return nil }
        let offset = SyncMath.median(offsets), errors = offsets.map { abs($0 - offset) }
        return Fit(transform: .affine(offset: offset, ratio: 1), lines: found.count, heldOut: found.count - 1, regions: found.count, median: SyncMath.median(errors),
                   p90: errors.max()!, change: abs(offset))
    }
}
