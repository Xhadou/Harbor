import Foundation

/// What to do and say with what the sync came to (use-auto-sync.helpers.ts, use-auto-sync.ts).
public extension SyncRun {
    /// Whether going over another language could still help.
    static func shouldPivot(_ o: SyncOutcome) -> Bool {
        let d = o.decision
        if d.outcome == .apply || ["metadata-hard-refuse", "consensus-wrong-content", "already-good", "consensus-audio-unverified"].contains(d.rule) { return false }
        return !(d.rule == "quality-measurement" && d.reason.contains("remote audio verification could not finish"))
    }

    /// The film's address wouldn't be read a second time, but what mpv has of it can be listened to.
    /// Only when the viewer asked: nothing waits that long by itself.
    static func shouldListen(_ o: SyncOutcome, _ kind: SyncRequest.Kind) -> Bool {
        guard [.http, .hls, .debrid].contains(kind), o.decision.outcome == .refuse else { return false }
        let reason = o.decision.reason
        switch o.decision.rule {
        case "quality-measurement": return reason.contains("remote audio verification could not finish") || reason.contains("insufficient data") || reason.contains("insufficient-data")
        case "never-worse": return reason.hasSuffix("below absolute floor")
        case "promotion": return true
        case "no-candidate":
            return ["insufficient-data", "audio-unavailable", "timeout"].contains { reason.contains("audio verification was unavailable (\($0))") }
                || reason.contains("Audio was analyzed, but speech did not align reliably")
        default: return false
        }
    }

    /// Why nothing was moved, for the viewer.
    static func refusal(_ d: SyncDecision) -> String {
        switch d.rule {
        case "never-worse" where d.reason.hasSuffix("below absolute floor"):
            return "After the proposed adjustment, the subtitle lines still did not line up reliably with speech. No timing change was applied."
        case "promotion":
            return "Harbor found a possible timing change, but the evidence was too weak to suggest it. Try Sync from playback during a scene with clear dialogue."
        case "quality-measurement" where d.reason.contains("insufficient data"):
            return "Harbor couldn't read the audio needed to check the sync. If this is a torrent, let more of the video download; otherwise try a different source."
        case "quality-measurement" where ["timeout", "audio-unavailable", "ffmpeg-unavailable"].contains(where: d.reason.contains):
            return "Harbor couldn't finish verifying the subtitle timing through a separate audio read. Playback can still be fine. Try Sync from playback to analyze buffered audio, or use Manual offset."
        default: return d.reason
        }
    }

    /// One answer against a later one, as more of a torrent arrives.
    static func rank(_ o: SyncOutcome) -> Int {
        let rated = if case .affine(_, let r)? = o.candidate { abs(r - 1) > 1e-6 } else { false }
        return o.decision.outcome.rawValue * 100 + (rated ? 10 : 0) + Int(JS.round(o.decision.chance * 9))
    }
}

/// How much of a torrent can be listened to.
public struct SyncAvailability: Equatable, Sendable {
    public var windows: Int
    public var fraction: Double
    public var late: Bool
    public var whole: Bool
    /// `whole`: its first and last part, which its hash is made from.
    public init(windows: Int, fraction: Double, late: Bool, whole: Bool) { self.windows = windows; self.fraction = fraction; self.late = late; self.whole = whole }

    /// Enough has come since to try again.
    public func grew(since last: SyncAvailability?) -> Bool { last.map { fraction >= $0.fraction + 0.08 || late && !$0.late } ?? true }
}

/// The correction a subtitle inside the film gives, as an outcome (use-auto-sync.ts).
public extension SyncReference.Fit {
    func outcome(byTiming: Bool) -> SyncOutcome {
        let reason = aligned ? "The downloaded subtitle already matches the embedded subtitle near this scene. Spoken-audio timing is not verified."
            : sceneOnly ? "Estimated a local subtitle offset from matching dialogue near your playback position. Other scenes may need different adjustments."
            : "Estimated timing against embedded subtitles in this video, not independently verified against audio."
        let rule = aligned ? "embedded-reference-no-change" : sceneOnly ? "embedded-text-reference-local" : "embedded-text-reference"
        return SyncOutcome(decision: SyncDecision(outcome: aligned ? .refuse : strong && !sceneOnly ? .apply : .offer, reason: reason, rule: rule,
                                                  chance: byTiming ? 0.65 : strong ? 0.99 : 0.92, transform: transform), candidate: transform)
    }
}

/// Syncing by what is playing: a few seconds the player has already loaded, listened to on their own
/// (playback-asr.ts, playback-timeline-error.ts and the listening half of use-auto-sync.ts).
public enum SyncPlayback {
    public struct Problem: LocalizedError, Equatable {
        public var errorDescription: String?
        /// The model that is missing, to be offered.
        public var model: String?
        public init(_ words: String, model: String? = nil) { errorDescription = words; self.model = model }
    }

    /// An address that a second reader may open. The film's own servers on this Mac belong to the player.
    public static func canReadAgain(_ url: String) -> Bool {
        guard let u = URLComponents(string: url), ["http", "https"].contains(u.scheme?.lowercased()), let h = u.host?.lowercased() else { return false }
        return !(h == "localhost" || h.hasSuffix(".localhost") || h.hasPrefix("127.") || h == "0.0.0.0" || h == "[::1]" || h == "::1" || h == "[::]" || h == "::")
    }

    /// Why the loaded sound couldn't be placed in the film, by the helper's own code.
    public static func timeline(_ code: String) -> Problem? {
        guard let r = code.firstMatch(of: /cache-(?:audio-timeline|subtitle)-[a-z-]+/) else { return nil }
        let words = switch String(r.0) {
        case "cache-subtitle-timeout": "Reading embedded subtitle timings from the playback cache timed out."
        case "cache-subtitle-track-ambiguous": "The playback cache does not contain exactly one embedded subtitle track. Turn off secondary subtitles and let more dialogue buffer before retrying."
        case "cache-subtitle-invalid": "The embedded subtitle timestamps could not be read reliably."
        case "cache-subtitle-read-failed": "Harbor could not decode the embedded subtitle timings from the playback cache."
        case "cache-subtitle-insufficient": "Too few embedded subtitle timings are buffered. Let a dialogue scene play, then try again."
        case "cache-audio-timeline-timeout": "Verifying the buffered audio against the source timed out."
        case "cache-audio-timeline-cache-timeout": "Reading timestamps from the local playback cache timed out."
        case "cache-audio-timeline-source-timeout": "Opening or seeking the source stream to verify buffered audio timestamps timed out."
        case "cache-audio-timeline-probe-failed": "Harbor could not read packet timestamps for the audio verification."
        case "cache-audio-timeline-invalid": "The audio verification returned missing or unsupported timestamp data."
        case "cache-audio-timeline-unverified": "The two buffered audio excerpts could not establish consistent timing. Try again after more audio has buffered."
        case "cache-audio-timeline-discontinuous": "The cached audio timestamps contain gaps or disagree between excerpts."
        default: "Harbor could not verify the buffered audio timeline."
        }
        return Problem(words + " No correction was applied.")
    }

    /// Why listening found nothing.
    public static func failure(heard: Bool, code: String?) -> Problem {
        let c = code ?? ""
        if c.contains("not-enough-cues") { return Problem("There aren't enough subtitle lines in this playback excerpt. Seek to a dialogue-heavy scene and try again.") }
        if heard { return Problem("Harbor decoded the cached audio, but couldn't confirm a reliable subtitle offset. Try another scene or Manual offset.") }
        if ["cache-audio", "ffmpeg", "timeout"].contains(where: c.contains) {
            return Problem("Harbor couldn't extract usable audio from this playback cache. Try another source or a downloaded file.")
        }
        return Problem("Playback audio was unavailable for subtitle syncing. Try another source or Manual offset.")
    }

    /// Which model hears this film's language, once everything it takes is in place.
    public static func model(chosen: String?, audio: String?, subtitle: String?, on: Bool, anyLanguage: Bool, status: (String) async throws -> SpeechModel) async throws -> String {
        guard on else { throw Problem("Moonshine was not used. Enable Smart resync with speech recognition in Auto sync settings.") }
        let a = SubLang.normalize(audio), s = SubLang.normalize(subtitle)
        if !a.isEmpty, !s.isEmpty, a != "und", s != "und", a != s, !anyLanguage {
            throw Problem("Cross-language matching is off. Enable Match subtitles across languages in Auto sync settings.")
        }
        guard let lang = SpeechModel.language(chosen: chosen, audio: audio) else {
            throw Problem(chosen.map { !$0.isEmpty && $0 != "auto" } == true ? "Moonshine does not support the chosen override language. Silero remains available."
                : "Moonshine cannot select a supported model from this audio track. Silero remains available; you can choose a language manually in Settings.")
        }
        let m = try await status(lang)
        if !m.supported { throw Problem("Moonshine testing requires Python 3. Install Python first.") }
        if !m.runtime { throw Problem("Install the Moonshine testing runtime in Auto sync settings first.") }
        if !m.installed { throw Problem("The \(SubLang.name(lang)) Moonshine model is not installed. No model was downloaded. Silero remains available.", model: lang) }
        return lang
    }

    private static let written = JSRegex(#"[\p{L}\p{N}]"#, "u")

    /// The scene's delay by when its words are said. `peak` and `lines` tell silence from words without times.
    public static func offset(_ heard: [SyncHeard], cues: [ClosedRange<Double>], peak: Double, lines: Int) throws -> Double {
        let speech = heard.flatMap(\.words).filter { written.test($0.text) && $0.start.isFinite && $0.end.isFinite && $0.end > $0.start }.map { $0.start...$0.end }
        if speech.isEmpty {
            if peak < 0.002, !heard.isEmpty { throw Problem("The extracted playback audio is nearly silent. Play a scene with audible dialogue and try again.") }
            if lines == 0 {
                throw Problem("Moonshine did not recognize speech in the sampled audio. Check that its selected language matches the audio track, or try a different dialogue scene.")
            }
            throw Problem("Moonshine recognized some dialogue but could not provide reliable word or phrase timestamps for this sample. Try another dialogue scene.")
        }
        guard let o = SyncSpeech.sceneOffset(speech, cues, heard.map(\.span)) else {
            throw Problem("Moonshine processed the audio, but the speech and subtitle timing did not agree on a reliable shift. Try another dialogue scene or Manual offset.")
        }
        return o
    }

    /// One scene's delay is always a question to the viewer.
    public static func outcome(_ t: SyncTransform, sure: Double) -> SyncOutcome {
        SyncOutcome(decision: SyncDecision(outcome: .offer, reason: "Single-scene dialogue estimate, confirm timing", rule: "live-tap", chance: sure, transform: t), candidate: t)
    }

    /// The film's times of the lines near a clip, from the clip's start.
    public static func lines(_ cues: [SubCue], from start: Double) -> [ClosedRange<Double>] {
        cues.filter { SyncWords.isDialogue($0.text) && $0.end >= $0.start }.map { ($0.start - start)...($0.end - start) }
    }
}

/// Choosing the delay a subtitle starts with: one kept for a film's downloaded subtitles is never put on
/// the film's own (player/subtitle-delay-scope.ts).
public func startingDelay(external: Bool?, saved: Double?, savedExternal: Bool?) -> Double {
    guard let external, let saved, saved.isFinite, abs(saved) <= 120, savedExternal ?? true == external else { return 0 }
    return saved
}

public extension SyncRequest.Kind {
    /// What a film comes from (autosync/torrent-sync.ts); nil for one the player's own servers on this Mac
    /// hand out, which can't be read a second time.
    init?(url: String, infoHash: String?) {
        let u = url.lowercased(), hashed = infoHash?.isEmpty == false
        let here = u.contains(/^https?:\/\/(127\.0\.0\.1|localhost|\[::1\])[:\/]/)
        if here { guard hashed, u.contains("/stream/") else { return nil }; self = .torrent }
        else if hashed, u.hasPrefix("http://") || u.hasPrefix("https://") { self = .debrid }
        else { self = u.contains(".m3u8") ? .hls : u.hasPrefix("file://") || u.hasPrefix("/") ? .local : .http }
    }
}
