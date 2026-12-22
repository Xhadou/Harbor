import Foundation

/// What the native helper measures, given by the app so that everything that decides stays testable.
public protocol SyncEngine: Sendable {
    func score(_ film: SyncRequest, _ t: SyncTransform, _ check: SyncCheck?) async throws -> SyncScore?
    func shift(_ film: SyncRequest, late: Bool) async throws -> SyncShift?
    func hash(_ film: SyncRequest) async throws -> (hash: String, size: Int)
    func speechModel(_ lang: String) async throws -> SpeechModel
    func transcribe(_ film: SyncRequest, lang: String, count: Int, length: Double?) async throws -> [SyncHeard]
}

public struct SyncScore: Sendable {
    public var match, coverage, z: Double
    public var ids: [String] = []
    public var windows: [SyncWindow] = []
    public var provenance, asked: String?
    public var speech, lines: Double?
    public var speechParts, lineParts: Int?
    public init(match: Double, coverage: Double, z: Double) { self.match = match; self.coverage = coverage; self.z = z }
}

public struct SyncShift: Sendable {
    public var offset, ratio, confidence: Double
    public var windows: [String]
    public init(offset: Double, ratio: Double, confidence: Double, windows: [String] = []) { self.offset = offset; self.ratio = ratio; self.confidence = confidence; self.windows = windows }
}

/// Whether the words can be heard: the helper's own runtime, and the language's model.
public struct SpeechModel: Equatable, Sendable {
    public var lang: String
    public var installed, runtime, supported: Bool
    public init(lang: String, installed: Bool, runtime: Bool, supported: Bool) { self.lang = lang; self.installed = installed; self.runtime = runtime; self.supported = supported }

    /// Languages there is a model for (moonshine-models.ts).
    public static let languages = ["en", "ar", "de", "es", "ja", "zh", "tl", "vi"]

    /// The one chosen in Settings, or the film's own.
    public static func language(chosen: String?, audio: String?) -> String? {
        let l = chosen.flatMap { $0.isEmpty || $0 == "auto" ? nil : $0 } ?? audio
        let base = SubLang.base(SubLang.normalize(l))
        return languages.contains(base) ? base : nil
    }
}

public struct SyncHeard: Sendable {
    public var span: SyncSpan
    public var lang: String?
    public var words: [SyncPhrase]
    public init(span: SyncSpan, lang: String?, words: [SyncPhrase]) { self.span = span; self.lang = lang; self.words = words }
}

/// A native score as evidence: parts of the film kept out of a fit count only when the helper says so
/// itself, in the words that were asked for (autosync/direct-validation.ts).
enum SyncMeasuring {
    static let direct = "direct-middle-held-out-v2", torrent = "torrent-middle-held-out-v1"
    private static let usual: Set = ["validation-middle-a", "validation-middle-b"]

    static func measurement(_ s: SyncScore?, _ check: SyncCheck?, torrent isTorrent: Bool) -> SyncMeasurement {
        guard let s else { return .unknown(.tooLittle) }
        let q = SyncQuality(match: s.match, coverage: s.coverage, z: s.z)
        guard let check else { return .of(q) }
        guard heldOut(s, check, isTorrent) else { return .unknown(.tooLittle) }
        return .of(q, .init(ids: s.ids, provenance: s.provenance, asked: s.asked))
    }

    private static func heldOut(_ s: SyncScore, _ c: SyncCheck, _ isTorrent: Bool) -> Bool {
        let ids = Set(s.ids), named = !c.windows.isEmpty
        guard !ids.isEmpty, ids.count == s.ids.count,
              s.provenance == (isTorrent ? named ? "torrent-explicit-held-out-v1" : torrent : named ? "direct-explicit-held-out-v1" : direct),
              c.provenance == nil || s.asked == c.provenance else { return false }
        if named {
            guard c.windows.count == ids.count, Set(c.windows.map(\.id)) == ids, s.windows.count == c.windows.count else { return false }
            for w in c.windows {
                guard let own = s.windows.last(where: { $0.id == w.id }), own.from.isFinite, own.to.isFinite, abs(own.from - w.from) <= 0.002, abs(own.to - w.to) <= 0.002 else { return false }
            }
        } else if ids != usual { return false }
        return !c.without.contains(where: ids.contains)
    }
}

/// Short notes of what each step came to, for the log and for the reason given when nothing was found.
final class SyncNotes: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []
    func add(_ s: String) { lock.withLock { if all.count < 28 { all.append(s) } } }
    var list: [String] { lock.withLock { all } }
}

/// The ports filled in from the helper and the network (autosync/context.ts). Each has its own limit:
/// one slow answer never holds the others up.
public struct SyncListening: Sendable {
    let engine: any SyncEngine
    let notes = SyncNotes()
    /// Told when the model for the film's language would help and isn't there.
    var missingModel: (@Sendable (String) -> Void)?

    public init(_ engine: any SyncEngine, missingModel: (@Sendable (String) -> Void)? = nil) { self.engine = engine; self.missingModel = missingModel }

    /// `speechLang` is Settings' choice of model; nil leaves the words out.
    public func ports(for film: SyncRequest, speechLang: String?) -> SyncPorts {
        let last = LastFit()
        var p = SyncPorts(measure: { f, t, c in await measure(f, t, c) })
        p.speech = { f, late in
            let fit = await speech(f, late: late)
            last.windows = fit?.windows ?? []
            return fit
        }
        if !film.isTorrent { p.pieces = { f, t in await pieces(f, t, windows: last.windows) } }
        if let speechLang { p.transcribe = { f, spans in await transcribe(f, spans, chosen: speechLang) } }
        p.notes = { notes.list }
        return p
    }

    private final class LastFit: @unchecked Sendable {
        private let lock = NSLock()
        private var ids: [String] = []
        var windows: [String] { get { lock.withLock { ids } } set { lock.withLock { ids = newValue } } }
    }

    // MARK: How well it fits

    func measure(_ film: SyncRequest, _ t: SyncTransform, _ check: SyncCheck?) async -> SyncMeasurement {
        if film.isTorrent, !t.isAffine { return .unknown(.unsupported) }
        let m = await OnlineSubtitles.within(30) { await score(film, t, check) } ?? .unknown(.timeout)
        if check != nil {
            let stage = t == .identity ? "baseline" : "post"
            if let q = m.quality {
                notes.add("\(stage):ncc-\(JS.toFixed(q.match, 3))")
                notes.add("\(stage):coverage-\(JS.toFixed(q.coverage, 2))")
            } else { notes.add("\(stage):\(m.reason!.rawValue)") }
        }
        return m
    }

    private func score(_ film: SyncRequest, _ t: SyncTransform, _ check: SyncCheck?) async -> SyncMeasurement {
        do {
            let s = try await engine.score(film, t, check)
            if film.isTorrent { return SyncMeasuring.measurement(s, check, torrent: true) }
            if s == nil { notes.add("audio:native-no-score") }
            if let s, check != nil {
                if let v = s.speech { notes.add("audio:speech-fraction-\(JS.toFixed(v, 3))") }
                if let v = s.lines { notes.add("audio:cue-fraction-\(JS.toFixed(v, 3))") }
                if let v = s.speechParts { notes.add("audio:speech-segments-\(v)") }
                if let v = s.lineParts { notes.add("audio:cue-segments-\(v)") }
            }
            let m = SyncMeasuring.measurement(s, check, torrent: false)
            if s != nil, check != nil, m.quality == nil { notes.add("audio:heldout-provenance-rejected") }
            return m
        } catch {
            return .unknown(Self.unknown(error, film.isTorrent ? { _ in } : notes.add))
        }
    }

    private static let decoding = JSRegex(#"ffmpeg-failed:(http-auth|audio-track|remote-seek|network-timeout|container|audio-decode|other)"#)

    /// Only known words are noted: what ffmpeg says can hold the film's address.
    static func unknown(_ error: any Error, _ note: (String) -> Void = { _ in }) -> SyncMeasurement.Unknown {
        let m = JS.lowercased(message(error))
        func has(_ s: String...) -> Bool { s.contains(where: m.contains) }
        if let g = decoding.groups(m), let what = g[1] { note("audio:\(what)") }
        else if has("scoring-timeout") { note("audio:scoring-timeout") }
        else if has("scoring-no-speech-timing-contrast", "scoring-no-subtitle-timing-contrast") { note("audio:timing-mask-no-contrast"); return .tooLittle }
        else if has("scoring-too-few-cues-in-sampled-windows") { note("audio:sampled-windows-too-few-cues"); return .tooLittle }
        else if has("scoring-no-speech-in-sampled-windows", "audio-window-no-speech") { note("audio:sampled-windows-no-speech"); return .tooLittle }
        if has("timeout", "cancelled") { return .timeout }
        if has("ffmpeg-unavailable", "ffmpeg not found") { return .noFFmpeg }
        if has("ffmpeg-failed:", "audio-decode:", "audio", "no stream") { return .noAudio }
        return has("unsupported", "not supported") ? .unsupported : .failed
    }

    static func message(_ error: any Error) -> String { error is CancellationError ? "cancelled" : (error as? any LocalizedError)?.errorDescription ?? "\(error)" }

    // MARK: Where people speak

    private static let score = JSRegex(#"ncc=(-?[0-9]+(?:\.[0-9]+)?)"#)

    private func speech(_ film: SyncRequest, late: Bool) async -> SyncSpeechFit? {
        let found: SyncSpeechFit?? = await OnlineSubtitles.within(film.isTorrent ? 60 : 45) { .some(await shift(film, late: late)) }
        guard let found else { notes.add("vad:timeout-or-no-candidate"); return nil }
        return found
    }

    private func shift(_ film: SyncRequest, late: Bool) async -> SyncSpeechFit? {
        do {
            guard let s = try await engine.shift(film, late: late) else { notes.add(film.isTorrent ? "vad:timeout-or-no-candidate" : "vad:no-candidate"); return nil }
            notes.add("vad:candidate")
            return SyncSpeechFit(transform: .affine(offset: s.offset, ratio: s.ratio), raw: s.confidence,
                                 quality: SyncQuality(match: s.confidence, coverage: 0.8, z: s.confidence >= 0.55 ? 8 : 0), windows: s.windows)
        } catch {
            let m = Self.message(error)
            notes.add(film.isTorrent ? "vad:timeout-or-no-candidate"
                : m.contains("subsync-low-confidence") ? "vad:low-confidence-ncc-\(JS.toFixed(Self.score.groups(m)?[1].flatMap(Double.init) ?? 0, 2))"
                : m.contains("timeout") ? "vad:timeout" : m.contains("ffmpeg") ? "vad:ffmpeg-error"
                : m.contains("no-audio") || m.contains("audio-windows") ? "vad:audio-unavailable" : "vad:unavailable")
            return nil
        }
    }

    /// Two halves two seconds apart, where one correction leaves many lines unspoken: a cut in the middle.
    private func pieces(_ film: SyncRequest, _ seed: SyncTransform, windows: [String]) async -> SyncSpeechFit? {
        let starts = film.cues.map(\.start)
        guard starts.count >= 8 else { return nil }
        let mid = starts.sorted()[starts.count / 2], (offset, ratio) = seed.lead
        guard mid.isFinite, mid > starts[0], mid < starts[starts.count - 1], let base = await measure(film, .affine(offset: offset, ratio: ratio), nil).quality else { return nil }
        var best = (q: base, t: SyncTransform?.none)
        for d in [-2.0, 2] {
            let t = SyncTransform.piecewise([.init(from: 0, to: mid, offset: offset, ratio: ratio), .init(from: mid, to: .infinity, offset: offset + d, ratio: ratio)])
            if let q = await measure(film, t, nil).quality, q.match > best.q.match { best = (q, t) }
        }
        guard let t = best.t, best.q.match >= base.match + 0.1 else { return nil }
        return SyncSpeechFit(transform: t, raw: best.q.match, quality: best.q, windows: windows)
    }

    // MARK: What is said

    private func transcribe(_ film: SyncRequest, _ spans: [SyncSpan], chosen: String) async -> SyncTranscript {
        guard let lang = SpeechModel.language(chosen: chosen, audio: film.audioLang) else { notes.add("moonshine:language-unsupported"); return SyncTranscript() }
        let limit = spans.contains { $0.length > 12 } ? 45.0 : 25
        return await OnlineSubtitles.within(limit) { () -> SyncTranscript? in
            let model = try? await engine.speechModel(lang)
            guard let model, model.installed else {
                if let model, model.supported, model.runtime { missingModel?(lang) }
                notes.add("moonshine:model-unavailable")
                return SyncTranscript()
            }
            let lengths = spans.map { max(5, $0.length) }.sorted()
            guard let heard = try? await engine.transcribe(film, lang: lang, count: spans.isEmpty ? 3 : spans.count, length: spans.isEmpty ? nil : lengths[lengths.count / 2]) else {
                notes.add("moonshine:transcription-failed")
                return SyncTranscript()
            }
            let t = Self.transcript(heard)
            notes.add(t.phrases.isEmpty ? "moonshine:no-speech" : "moonshine:transcribed")
            return t
        } ?? SyncTranscript()
    }

    static func transcript(_ heard: [SyncHeard]) -> SyncTranscript {
        var count: [String: Int] = [:]
        for h in heard { let l = SubLang.normalize(h.lang); if !l.isEmpty { count[l, default: 0] += 1 } }
        let words = heard.flatMap(\.words).map { SyncPhrase(start: $0.start, end: $0.end, text: JS.trim($0.text)) }.filter { !$0.text.isEmpty && $0.start.isFinite && $0.end.isFinite }
        return SyncTranscript(phrases: words.stableSorted({ $0.start }), lang: count.min { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }?.key,
                              windows: heard.map(\.span).filter { $0.start.isFinite && $0.length.isFinite && $0.length > 0 })
    }
}
