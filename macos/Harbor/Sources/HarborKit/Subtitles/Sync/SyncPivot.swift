import Foundation

/// Syncing a subtitle in one language to a film spoken in another (autosync/pivot-runtime.ts and pivot.ts).
/// When people speak may already be enough. If not, a subtitle in the film's own language is held
/// against its sound, and the viewer's against that one.
struct SyncPivot {
    struct Candidate: Equatable, Sendable {
        var id, lang: String
        var exact: Bool
        var release: Double
        var risk = 0.0
        var popularity = 0.0
    }

    struct Prepared: Sendable { var cues: [SubCue]; var healthy: Bool }

    struct Verdict: Equatable { var outcome: SyncDecision.Outcome; var rule, reason: String }

    /// What speaks for a correction found this way.
    struct Evidence: Equatable {
        var pivotMeasured: Bool
        var pivotMatch, pivotCoverage: Double
        var otherCut: Bool
        var healthy: Bool
        var anchors: Int
        var coverage: Double
        var regions: [Double]
        var heldOutError: Double?
        var before, after: Double?
    }

    static let fewCues = 8

    static func base(_ lang: String?) -> String { SubLang.base(SubLang.normalize(lang)) }

    static func isEligible(_ film: SyncRequest) -> Bool {
        func known(_ l: String) -> Bool { l != "und" && l.wholeMatch(of: /[a-z]{2,3}/) != nil }
        let a = base(film.audioLang), s = base(film.subtitleLang)
        return known(a) && known(s) && a != s && film.cues.count >= fewCues && (film.format == .srt || film.format == .vtt)
    }

    static func rank(_ all: [Candidate], for lang: String) -> [Candidate] {
        all.filter { base($0.lang) == base(lang) }.map { c in
            var c = c
            c.release = SyncMath.unit(c.release); c.risk = SyncMath.unit(c.risk); c.popularity = max(0, c.popularity)
            return c
        }.stableSorted { a, b in
            if a.exact != b.exact { return a.exact ? -1 : 1 }
            if a.release != b.release { return b.release - a.release }
            if a.risk != b.risk { return a.risk - b.risk }
            if a.popularity != b.popularity { return b.popularity - a.popularity }
            return a.id == b.id ? 0 : a.id.isBefore(b.id) ? -1 : 1
        }
    }

    /// Only ever an offer: the released app's own measure for applying one unasked isn't released.
    static func judge(_ e: Evidence) -> Verdict {
        func no(_ rule: String, _ reason: String) -> Verdict { Verdict(outcome: .refuse, rule: rule, reason: reason) }
        if !e.pivotMeasured { return no("pivot-audio-validation", "The pivot subtitle was not validated against the selected audio.") }
        if e.otherCut { return no("pivot-wrong-cut", "The pivot or final subtitle appears to be from a different cut.") }
        if !e.healthy { return no("pivot-subtitle-health", "The pivot or target subtitle failed subtitle-health checks.") }
        if e.pivotMatch < 0.5 || e.pivotCoverage < 0.45 { return no("pivot-audio-quality", "The pivot does not align strongly enough with the selected audio.") }
        if e.anchors < 5 || e.coverage < 0.35 || e.regions.min()! < 0.25 {
            return no("pivot-anchor-coverage", "Cross-language alignment did not produce enough timeline coverage.")
        }
        if let r = e.heldOutError, r > 1.5 { return no("pivot-held-out", "The fitted transform failed held-out anchor validation.") }
        if let b = e.before, let a = e.after, a < b - 0.02 { return no("pivot-never-worse", "The pivot-derived transform makes measured alignment worse.") }
        return Verdict(outcome: .offer, rule: "pivot-safety-ceiling", reason: "The pivot estimate is plausible but lacks evidence required for automatic application.")
    }

    let film: SyncRequest
    let ports: SyncPorts
    var search: @Sendable (String) async -> [Candidate]
    var fetch: @Sendable (Candidate) async -> Prepared?

    func run() async -> SyncOutcome? {
        guard Self.isEligible(film), Self.isHealthy(film.cues, film.subtitleLang, text: film.cues.map(\.text).joined(separator: "\n")) else { return nil }
        if let byTiming = await speechTiming() { return byTiming }

        struct Attempt { var c: Candidate; var verdict: Verdict; var fit: SyncTransform?; var align: SyncAlign?; var evidence: Evidence? }
        var all: [Attempt] = []
        for c in Self.rank(await search(Self.base(film.audioLang)), for: Self.base(film.audioLang)).prefix(3) {
            guard !Task.isCancelled, let p = await fetch(c) else { continue }
            let own = await measure(p)
            let mapped = p.cues.map { cue in
                let a = own.transform(cue.start), b = own.transform(cue.end)
                return SubCue(start: min(a, b), end: max(a + 0.01, b), text: cue.text)
            }
            let align = SyncAlign(film.cues, mapped)
            let enough = align.anchors.count >= 8
            let held = enough ? align.anchors.enumerated().filter { $0.offset % 4 == 1 }.map(\.element) : []
            guard let fit = SyncFit(enough ? align.anchors.enumerated().filter { $0.offset % 4 != 1 }.map(\.element) : align.anchors)?.transform else { continue }
            let target = await heldOut(fit, held)
            let e = Evidence(pivotMeasured: own.sure, pivotMatch: own.match, pivotCoverage: own.coverage, otherCut: own.otherCut || target?.otherCut == true,
                             healthy: p.healthy, anchors: align.anchors.count, coverage: align.coverage, regions: align.regions,
                             heldOutError: held.isEmpty ? nil : SyncMath.median(held.map { abs($0.target - fit($0.source)) }), before: target?.before, after: target?.after)
            all.append(Attempt(c: c, verdict: Self.judge(e), fit: fit, align: align, evidence: e))
        }
        let best = all.stableSorted { a, b in
            if a.verdict.outcome != b.verdict.outcome { return Double(b.verdict.outcome.rawValue - a.verdict.outcome.rawValue) }
            let ca = a.evidence?.coverage ?? 0, cb = b.evidence?.coverage ?? 0
            if ca != cb { return cb - ca }
            if a.c.release != b.c.release { return b.c.release - a.c.release }
            return a.c.id == b.c.id ? 0 : a.c.id.isBefore(b.c.id) ? -1 : 1
        }.first
        guard let best, let fit = best.fit else { return nil }
        let raw = SyncMath.unit(best.c.release * 0.3 + (best.align?.confidence ?? 0) * 0.4 + (best.evidence?.pivotMatch ?? 0) * 0.3)
        return SyncOutcome(decision: SyncDecision(outcome: best.verdict.outcome, reason: best.verdict.reason, rule: best.verdict.rule,
                                                  chance: min(best.verdict.outcome == .offer ? 0.89 : 0.64, raw), transform: fit), candidate: fit)
    }

    /// The surer of what the usual way found and what this one did.
    static func better(_ usual: SyncOutcome, _ pivot: SyncOutcome?) -> SyncOutcome {
        guard let pivot else { return usual }
        if pivot.decision.outcome != usual.decision.outcome { return pivot.decision.outcome > usual.decision.outcome ? pivot : usual }
        return pivot.decision.chance > usual.decision.chance + 0.02 ? pivot : usual
    }

    // MARK: By when people speak

    private static let written = JSRegex(#"[\p{L}\p{N}]"#, "u")

    private func speechTiming() async -> SyncOutcome? {
        guard let transcribe = ports.transcribe else { return nil }
        let heard = await transcribe(film, SyncRun.windows(film.duration).map { SyncSpan(start: $0.start, length: min(30, film.duration - $0.start)) })
        let speech = heard.phrases.filter { $0.end > $0.start && Self.written.test($0.text) }.map { $0.start...$0.end }
        let cues = film.cues.filter { $0.end >= $0.start }.map { $0.start...$0.end }
        guard let t = SyncSpeech.filmTransform(speech, cues, heard.windows, maxLag: SyncGate.Bounds().maxOffset, duration: film.duration) else { return nil }
        // Judged on three other scenes, chosen by the subtitle alone so that the sound can't pick them.
        let (offset, ratio) = t.lead
        let moved = film.cues.map { SubCue(start: $0.start * ratio + offset, end: $0.end * ratio + offset, text: $0.text) }
        var spans: [(Double, Double)] = []
        for f in [0.25, 0.5, 0.75] {
            guard let s = SyncScene.near(film.duration * f, moved, duration: film.duration, length: 20).first(where: { s in
                heard.windows.allSatisfy { s.end <= $0.start || s.start >= $0.start + $0.length } && spans.allSatisfy { s.end <= $0.0 || s.start >= $0.1 }
            }) else { return nil }
            spans.append((s.start, s.end))
        }
        guard let check = Self.check(spans, film.duration) else { return nil }
        async let first = ports.measure(film, .identity, check)
        async let second = ports.measure(film, t, check)
        guard let before = Self.asked(await first, check), let after = Self.asked(await second, check),
              after.match >= SyncGate.minMatch, after.coverage >= SyncGate.minCoverage, after.match - before.match >= SyncGate.improvement else { return nil }
        let reason = ratio == 1 ? "Speech and subtitle timing agree on a shift across multiple scenes."
            : "Speech timing indicates gradual subtitle drift. This adjusts timing across the episode; review it before keeping it."
        return SyncOutcome(decision: SyncDecision(outcome: .offer, reason: reason, rule: "cross-language-speech-timing", chance: SyncGate.offerFloor, transform: t),
                           candidate: t, bestEffort: true)
    }

    // MARK: Against the sound

    private struct Own { var sure = false; var transform = SyncTransform.identity; var match = 0.0, coverage = 0.0; var otherCut = false }

    /// The film's-language subtitle on the film's speech, moved only if that is clearly better.
    private func measure(_ p: Prepared) async -> Own {
        let lang = Self.base(film.audioLang)
        var f = film
        f.cues = p.cues
        f.audioLang = lang; f.subtitleLang = lang; f.preferredLangs = [lang]; f.languages = [lang]
        let own = f, fit = await ports.speech?(own, true)
        let windows = fit.flatMap { $0.windows.isEmpty || $0.windows.contains { JS.trim($0).isEmpty } || Set($0.windows).count != $0.windows.count ? nil : $0.windows }
        let check = SyncCheck(without: windows ?? [], provenance: "pivot-vad-held-out-v1")
        async let first = ports.measure(own, .identity, check)
        async let second: SyncMeasurement? = fit != nil && windows != nil ? ports.measure(own, fit!.transform, check) : nil
        guard let still = Self.trusted(await first, check) else { return Own() }
        var best = (still.0, SyncTransform.identity)
        if let fit, let moved = await second.flatMap({ Self.trusted($0, check) }), moved.1.provenance == still.1.provenance, Set(moved.1.ids) == Set(still.1.ids),
           moved.0.match - still.0.match + 1e-9 >= SyncGate.improvement, moved.0.match >= 0.55, moved.0.coverage >= 0.55 {
            best = (moved.0, fit.transform)
        }
        let q = best.0
        return Own(sure: q.match >= 0.55 && q.coverage >= 0.55, transform: best.1, match: q.match, coverage: q.coverage, otherCut: q.match < 0.25 || q.coverage < 0.2)
    }

    private static func trusted(_ m: SyncMeasurement, _ check: SyncCheck) -> (SyncQuality, SyncMeasurement.HeldOut)? {
        guard let q = m.quality, let h = m.heldOut, h.provenance == SyncMeasuring.direct || h.provenance == SyncMeasuring.torrent, h.asked == check.provenance,
              !h.ids.isEmpty, Set(h.ids).count == h.ids.count, !h.ids.contains(where: check.without.contains) else { return nil }
        return (q, h)
    }

    /// The lines kept out of the fit, on the film's sound where they should be.
    private func heldOut(_ t: SyncTransform, _ held: [SyncAnchor]) async -> (before: Double, after: Double, otherCut: Bool)? {
        guard held.count >= 3 else { return nil }
        var picked = Set<Int>()
        for a in held {
            func away(_ i: Int) -> Double { abs((film.cues[i].start + film.cues[i].end) / 2 - a.source) }
            guard let i = film.cues.indices.min(by: { away($0) < away($1) }), away(i) <= 8 else { return nil }
            picked.insert(i)
        }
        guard picked.count >= 3, let check = Self.check(held.map { (max(0, $0.target - 8), $0.target + 8) }, film.duration) else { return nil }
        var f = film
        f.cues = picked.sorted().map { film.cues[$0] }
        let some = f
        async let first = ports.measure(some, .identity, check)
        async let second = ports.measure(some, t, check)
        guard let before = Self.asked(await first, check), let after = Self.asked(await second, check) else { return nil }
        return (before.match, after.match, after.match < 0.3 || after.coverage < 0.25)
    }

    static func check(_ spans: [(Double, Double)], _ duration: Double) -> SyncCheck? {
        let w = spans.enumerated().map { SyncWindow(id: "pivot-held-out-\($0.offset + 1)", from: max(0, $0.element.0), to: min(duration, $0.element.1)) }
            .stableSorted { a, b in a.from != b.from ? a.from - b.from : a.id.isBefore(b.id) ? -1 : 1 }
        guard w.count >= 3, w.allSatisfy({ $0.from.isFinite && $0.to.isFinite && $0.to - $0.from >= 2 }), zip(w, w.dropFirst()).allSatisfy({ $0.to <= $1.from }) else { return nil }
        return SyncCheck(windows: w, provenance: "pivot-anchor-held-out-v1")
    }

    private static func asked(_ m: SyncMeasurement, _ check: SyncCheck) -> SyncQuality? {
        guard let q = m.quality, let h = m.heldOut, h.ids.count == check.windows.count, Set(h.ids) == Set(check.windows.map(\.id)), h.asked == check.provenance else { return nil }
        return q
    }

    // MARK: Whether a file is sound

    private static let arrow = JSRegex(#"(?:\d{1,2}:)?\d{1,2}:\d{2}[,.]\d{1,3}\s*-->\s*(?:\d{1,2}:)?\d{1,2}:\d{2}[,.]\d{1,3}"#, "u")
    private static let arabicLetter = JSRegex(#"\p{Script=Arabic}"#, "u"), newline = JSRegex(#"\r?\n"#, "u"), markup = JSRegex(#"<[^>]*>|\{[^}]*\}"#, "u")

    /// Its cues and its letters: a file read in the wrong encoding can't be aligned by its words.
    static func isHealthy(_ cues: [SubCue], _ lang: String?, text: String, encoding: Double? = nil) -> Bool {
        let bad = cues.count { !$0.start.isFinite || !$0.end.isFinite || $0.start < 0 || $0.end <= $0.start }, empty = cues.count { JS.trim($0.text).isEmpty }
        let broken = text.unicodeScalars.contains { c in
            c.value == 0xFFFD || c.value <= 8 || c.value == 0xB || c.value == 0xC || (0xE...0x1F).contains(c.value) || (0x7F...0x9F).contains(c.value)
        }
        guard cues.count >= fewCues, bad == 0, empty <= max(1, cues.count / 20), !broken, (encoding ?? 1) >= 0.72 else { return false }
        guard base(lang) == "ar" else { return true }
        // Arabic also has to read well (arabic-quality.ts).
        guard !newline.split(text).contains(where: { $0.contains("-->") && !arrow.test($0) }) else { return false }
        let n = Double(cues.count), sorted = cues.stableSorted({ $0.start }, { $0.end })
        let overlaps = zip(sorted, sorted.dropFirst()).count { $1.start < $0.end - 0.05 }
        let long = cues.count { newline.split($0.text).count > 2 }
        let fast = cues.count { Double(visible($0.text)) / ($0.end - $0.start) > 22 }
        var score = 1 - min(0.12, Double(unpaired(text)) * 0.03) - min(0.12, Double(empty) / n)
        score -= min(0.15, Double(overlaps) / n * 0.35) + min(0.1, Double(long) / n * 0.2) + min(0.12, Double(fast) / n * 0.25)
        return score >= 0.75 && Double(cues.count { arabicLetter.test($0.text) }) / n >= 0.5
    }

    private static func isDirection(_ c: UInt32) -> Bool { c == 0x61C || c == 0x200E || c == 0x200F || (0x202A...0x202E).contains(c) || (0x2066...0x2069).contains(c) }

    private static func visible(_ s: String) -> Int {
        markup.replacingAll(in: s, with: "").unicodeScalars.count { !$0.properties.isWhitespace && $0.value != 0xFEFF && !isDirection($0.value) }
    }

    /// Marks that turn the writing direction and are never turned back.
    private static func unpaired(_ s: String) -> Int {
        var embedded = 0, isolated = 0, alone = 0
        for c in s.unicodeScalars {
            switch c.value {
            case 0x202A, 0x202B, 0x202D, 0x202E: embedded += 1
            case 0x2066, 0x2067, 0x2068: isolated += 1
            case 0x202C: if embedded == 0 { alone += 1 } else { embedded -= 1 }
            case 0x2069: if isolated == 0 { alone += 1 } else { isolated -= 1 }
            default: break
            }
        }
        return alone + embedded + isolated
    }
}

extension SyncPivot.Candidate {
    /// One the search found, by how surely it is for this release.
    init(_ s: OnlineSubtitle, fit: ReleaseTags.Fit, index: Int) {
        id = "\(s.source.rawValue):\(s.id):\(index)"
        lang = s.lang
        exact = s.exactFile == true || s.match?.sure == .exact
        func score(_ x: OnlineSubtitle.Match.Sure?) -> Double { switch x { case .exact: 1; case .high: 0.92; case .medium: 0.72; case .low: 0.42; case .unknown: 0.25; case nil: 0 } }
        let ours: Double = switch fit.confidence { case .high: 0.92; case .medium: 0.72; case .low: fit.known ? 0.42 : 0.25; case .wrong: 0 }
        release = exact ? 1 : max(s.match?.level ?? 0, score(s.match?.sure), ours)
        let penalty = (fit.confidence == .wrong ? 1 : 0) + (s.machineTranslated == true ? 0.15 : 0) + (s.episodeConfirmed == false ? 0.15 : 0)
        risk = SyncMath.unit(max(1 - release, penalty))
        popularity = s.downloads ?? 0
    }
}
