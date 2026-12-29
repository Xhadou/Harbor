import Foundation

/// Listens to a film to time its subtitles. Cancelling a wait doesn't stop ffmpeg: name the work with a
/// session and end that with `cancel`.
public struct SubtitleSync: Sendable {
    let engine: Engine

    /// A film as ffmpeg opens it. `audio` is ffmpeg's name for the chosen track, such as "0:a:1".
    public struct Source: Sendable {
        public var url: String
        public var headers: [String: String]
        public var audio: String?
        public var duration: Double
        public var session: String?
        public init(url: String, headers: [String: String] = [:], audio: String? = nil, duration: Double, session: String? = nil) {
            self.url = url; self.headers = headers; self.audio = audio; self.duration = duration; self.session = session
        }
    }

    /// A file in a torrent that is still arriving: only what is there is listened to.
    public struct Torrent: Sendable {
        public var infoHash: String
        public var file: Int
        public var position: Double?
        public init(infoHash: String, file: Int, position: Double?) { self.infoHash = infoHash; self.file = file; self.position = position }
    }

    public struct Shift: Decodable, Equatable, Sendable {
        public let offsetSec, ratio, confidence: Double
        public let fitWindowIds: [String]?
        /// Whether the rate is certain; only of a torrent.
        public let ratioLocked: Bool?
    }

    public struct Window: Codable, Equatable, Sendable {
        public let id: String
        public let fromSec, toSec: Double
        public init(id: String, fromSec: Double, toSec: Double) { self.id = id; self.fromSec = fromSec; self.toSec = toSec }
    }

    /// A correction to be judged: one piece, or several with the times they are for.
    public struct Piece: Sendable {
        public var from, to, offset, ratio: Double
        public init(from: Double, to: Double, offset: Double, ratio: Double) { self.from = from; self.to = to; self.offset = offset; self.ratio = ratio }
    }

    public struct Check: Sendable {
        public var without: [String]
        public var windows: [Window]
        public var provenance: String?
        public init(without: [String], windows: [Window], provenance: String?) { self.without = without; self.windows = windows; self.provenance = provenance }
    }

    public struct Score: Decodable, Equatable, Sendable {
        public let ncc, coverage, z: Double
        public let windowIds: [String]?
        public let windows: [Window]?
        public let provenance, requestProvenance: String?
        public let speechFraction, subtitleFraction: Double?
        public let speechSegments, subtitleSegments: Int?
    }

    public struct Availability: Decodable, Equatable, Sendable {
        public struct Part: Decodable, Equatable, Sendable {}
        public let windows: [Part]
        public let headReady, tailReady, lateRegionReady: Bool
        public let downloadedFrac: Double
    }

    public struct Span: Encodable, Equatable, Sendable {
        public let startSec, lenSec: Double
        public init(startSec: Double, lenSec: Double) { self.startSec = startSec; self.lenSec = lenSec }
    }

    public struct Excerpt: Decodable, Equatable, Sendable {
        public let startSec, lenSec: Double
        public let timestampsAbsolute: Bool
        public let srt: String
    }

    /// Sound the player had loaded, as a file of its own.
    public struct Clip: Decodable, Equatable, Sendable {
        public let path: String
        public let durationSec, startSec: Double
        /// When the film's own subtitles are shown in it, from its start.
        public let subtitleIntervals: [[Double]]?
    }

    public struct Hash: Decodable, Equatable, Sendable { public let hash: String; public let size: Int }

    /// The speech model of a language, and what runs it.
    public struct Model: Decodable, Equatable, Sendable { public let supported, runtimeInstalled, installed: Bool; public let language: String }

    public struct Heard: Decodable, Equatable, Sendable {
        public struct Token: Decodable, Equatable, Sendable { public let text: String; public let t0, t1: Double }
        public struct Stats: Decodable, Equatable, Sendable { public let recognizedLines, retryRecognizedLines: Int; public let audioPeak: Double }
        public let startSec, lenSec: Double
        public let lang: String
        public let tokens: [Token]
        public let stats: Stats?
    }

    private struct Arguments: Encodable {
        var url: String?, headers: [String: String]?, cues: [[Double]]?, durationSec: Double?, mapSpec: String?, sessionId: String?
        var infoHash: String?, fileIdx: Int?, positionSec: Double?, wantLate: Bool?
        var windowStartSec: Double?, fromStart: Bool?, playbackClip: Bool?, reportFailures: Bool?, sampledOnly: Bool?
        var transform: Transform?, offsetSec: Double?, ratio: Double?
        var validation: Bool?, excludeWindowIds: [String]?, validationWindows: [Window]?, validationProvenance: String?
        var subLang: String?, probeCount: Int?, windowSec: Double?

        init(_ s: Source, cues: [[Double]]? = nil, torrent: Torrent? = nil) {
            url = s.url; headers = s.headers.isEmpty ? nil : s.headers; self.cues = cues; durationSec = s.duration; mapSpec = s.audio; sessionId = s.session
            infoHash = torrent?.infoHash; fileIdx = torrent?.file; positionSec = torrent?.position
        }
    }

    private struct Transform: Encodable {
        struct Segment: Encodable { var fromSec, toSec, offsetSec, ratio: Double }
        var kind: String, offsetSec: Double?, ratio: Double?, segments: [Segment]?
    }

    // MARK: Timing

    public func shift(_ s: Source, cues: [[Double]], torrent: Torrent? = nil, late: Bool = false) async throws -> Shift? {
        var a = Arguments(s, cues: cues, torrent: torrent)
        a.sampledOnly = true
        if torrent != nil { a.wantLate = late } else { a.reportFailures = true }
        return try await engine.call(torrent == nil ? "sync_subtitle" : "torrent_sync_subtitle", a)
    }

    /// One scene's delay: from the film at `start`, or from a clip taken out of the player, whose lines count from its own start.
    public func sceneShift(_ s: Source, cues: [[Double]], start: Double? = nil) async throws -> Shift? {
        var a = Arguments(s, cues: cues)
        a.windowStartSec = start; a.playbackClip = true; a.reportFailures = true; a.fromStart = false
        return try await engine.call("sync_subtitle", a)
    }

    public func score(_ s: Source, cues: [[Double]], _ pieces: [Piece], check: Check?, torrent: Torrent? = nil) async throws -> Score? {
        var a = Arguments(s, cues: cues, torrent: torrent)
        if torrent != nil, let p = pieces.first { a.offsetSec = p.offset; a.ratio = p.ratio }
        else if pieces.count == 1 { a.transform = Transform(kind: "affine", offsetSec: pieces[0].offset, ratio: pieces[0].ratio, segments: nil) }
        // JSON has no word for "to the end".
        else { a.transform = Transform(kind: "piecewise", offsetSec: nil, ratio: nil, segments: pieces.map { .init(fromSec: $0.from, toSec: min($0.to, 1e9), offsetSec: $0.offset, ratio: $0.ratio) }) }
        a.validation = check != nil; a.excludeWindowIds = check?.without; a.validationWindows = check?.windows; a.validationProvenance = check?.provenance
        return try await engine.call(torrent == nil ? "subsync_score_transform" : "torrent_score_transform", a)
    }

    public func availability(infoHash: String, file: Int, duration: Double) async throws -> Availability {
        struct A: Encodable { let infoHash: String, fileIdx: Int, durationSec: Double }
        return try await engine.call("torrent_sync_availability", A(infoHash: infoHash, fileIdx: file, durationSec: duration))
    }

    public func hash(_ s: Source, size: Int?) async throws -> Hash {
        struct A: Encodable { let url: String, headers: [String: String]?, size: Int? }
        return try await engine.call("compute_moviehash", A(url: s.url, headers: s.headers.isEmpty ? nil : s.headers, size: size))
    }

    /// Several subtitles against the same stretches of sound: each as it lies, and moved to where it would fit best.
    public struct Trial: Decodable, Equatable, Sendable {
        public struct Quality: Decodable, Equatable, Sendable { public let ncc, coverage, z: Double }
        public let id: String
        public let invalid: Bool
        public let identity, best: Quality?
        public let offsetSec, ratio: Double?
        public let windowIds: [String]
        public let provenance: String

        /// Judged by sound it wasn't fitted to; anything else says nothing.
        public var counts: Bool { !invalid && provenance == "direct-middle-held-out-v2" && windowIds == ["validation-middle-a", "validation-middle-b"] }
    }

    /// Nil where there is no sound to go by.
    public func trial(_ s: Source, _ candidates: [[[Double]]]) async throws -> [Trial]? {
        struct Candidate: Encodable { let id: String, cues: [[Double]] }
        struct A: Encodable { let url: String, headers: [String: String]?, durationSec: Double, candidates: [Candidate], mapSpec: String?, sessionId: String? }
        return try await engine.call("subsync_preflight_candidates", A(url: s.url, headers: s.headers.isEmpty ? nil : s.headers, durationSec: s.duration,
                                                                      candidates: candidates.enumerated().map { Candidate(id: String($0.offset), cues: $0.element) }, mapSpec: s.audio, sessionId: s.session))
    }

    /// Lets films of this server be read though it stands in the viewer's own network, until the app quits.
    public func trust(_ url: String) async { try? await engine.run("subsync_trust_server", ["url": url]) }

    /// When somebody speaks in one stretch of the film.
    public func speech(_ s: Source, from: Double, length: Double) async throws -> [ClosedRange<Double>] {
        struct A: Encodable { let url: String, headers: [String: String]?, startSec, lenSec: Double, mapSpec: String? }
        let spans: [[Double]] = try await engine.call("vad_speech_window", A(url: s.url, headers: s.headers.isEmpty ? nil : s.headers, startSec: from, lenSec: length, mapSpec: s.audio))
        return spans.compactMap { $0.count == 2 && $0[1] > $0[0] ? $0[0]...$0[1] : nil }
    }

    public func cancel(session: String) async { try? await engine.run("subsync_cancel_session", ["sessionId": session]) }

    // MARK: The film's own subtitles, and what the player has loaded

    /// Lines of the film's `track`th subtitle in a few places.
    public func embedded(_ s: Source, track: Int, _ windows: [Span]) async throws -> [Excerpt] {
        struct A: Encodable { let source: String, headers: [String: String]?, streamIndex: Int, windows: [Span], sessionId: String? }
        return try await engine.call("subsync_embedded_reference", A(source: s.url, headers: s.headers.isEmpty ? nil : s.headers, streamIndex: track, windows: windows, sessionId: s.session))
    }

    /// All of the film's `track`th subtitle, as SRT.
    public func extract(_ s: Source, track: Int) async throws -> String {
        struct A: Encodable { let source: String, streamIndex: Int, headers: [String: String]? }
        return try await engine.call("subtitle_extract", A(source: s.url, streamIndex: track, headers: s.headers.isEmpty ? nil : s.headers))
    }

    /// Makes sound of what mpv dumped from its cache. The second, shorter dump places it in the film.
    public func prepare(clip: String, anchor: String, end: Double, anchorEnd: Double, subtitles: Bool, session: String?) async throws -> Clip {
        struct A: Encodable { let input, mapSpec: String, sessionId: String?, anchorInput: String, requestedEndSec, anchorEndSec: Double, embeddedSubtitles: Bool }
        return try await engine.call("subsync_prepare_cache_audio",
                                     A(input: clip, mapSpec: "0:a:0", sessionId: session, anchorInput: anchor, requestedEndSec: end, anchorEndSec: anchorEnd, embeddedSubtitles: subtitles))
    }

    // MARK: Words

    public func model(_ language: String) async throws -> Model { try await engine.call("moonshine_model_status", ["language": language]) }
    /// Fetches the language's model: tens of megabytes, only ever at the viewer's word.
    @discardableResult
    public func downloadModel(_ language: String) async throws -> Model { try await engine.call("moonshine_model_download", ["language": language]) }
    @discardableResult
    public func removeModel(_ language: String) async throws -> Model { try await engine.call("moonshine_model_remove", ["language": language]) }
    public func installRuntime() async throws { try await engine.run("moonshine_runtime_install") }

    public func transcribe(_ s: Source, lang: String, count: Int, length: Double?) async throws -> [Heard] {
        var a = Arguments(s)
        a.subLang = lang; a.probeCount = count; a.windowSec = length
        return try await engine.call("moonshine_transcribe_windows", a)
    }
}
