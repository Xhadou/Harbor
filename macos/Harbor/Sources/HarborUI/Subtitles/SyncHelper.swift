import Foundation
import HarborEngine
import HarborKit
import Synchronization

/// The Rust helper as the sync asks it: a film in, what was heard out.
struct SyncHelper: SyncEngine {
    let sync: SubtitleSync
    /// How much of a torrent is here; nil where all of it is, or it isn't known.
    var here: SyncAvailability?
    private let rate = Rate()

    init(_ sync: SubtitleSync, here: SyncAvailability? = nil) { self.sync = sync; self.here = here }

    private final class Rate: Sendable { let sure = Mutex<Bool?>(nil) }
    /// A torrent's correction whose rate another look could still change; nil when none was found.
    var rateSure: Bool? { rate.sure.withLock { $0 } }

    private func source(_ f: SyncRequest) -> SubtitleSync.Source {
        .init(url: f.url, headers: f.headers, audio: f.audioMap, duration: f.duration, session: f.session)
    }

    private func torrent(_ f: SyncRequest) -> SubtitleSync.Torrent? {
        f.isTorrent ? .init(infoHash: f.infoHash!, file: f.torrentFile, position: f.position) : nil
    }

    private func lines(_ f: SyncRequest) -> [[Double]] { f.cues.map { [$0.start, $0.end] } }

    func score(_ film: SyncRequest, _ t: SyncTransform, _ check: SyncCheck?) async throws -> SyncScore? {
        if film.isTorrent, here?.windows == 0 { return nil }
        let pieces: [SubtitleSync.Piece] = switch t {
        case .affine(let o, let r): [.init(from: 0, to: .infinity, offset: o, ratio: r)]
        case .piecewise(let s): s.map { .init(from: $0.from, to: $0.to, offset: $0.offset, ratio: $0.ratio) }
        }
        let check = check.map { c in
            SubtitleSync.Check(without: c.without, windows: c.windows.map { .init(id: $0.id, fromSec: $0.from, toSec: $0.to) }, provenance: c.provenance)
        }
        guard let s = try await sync.score(source(film), cues: lines(film), pieces, check: check, torrent: torrent(film)) else { return nil }
        var out = SyncScore(match: s.ncc, coverage: s.coverage, z: s.z)
        out.ids = s.windowIds ?? []
        out.windows = s.windows?.map { SyncWindow(id: $0.id, from: $0.fromSec, to: $0.toSec) } ?? []
        out.provenance = s.provenance; out.asked = s.requestProvenance
        out.speech = s.speechFraction; out.lines = s.subtitleFraction
        out.speechParts = s.speechSegments; out.lineParts = s.subtitleSegments
        return out
    }

    func shift(_ film: SyncRequest, late: Bool) async throws -> SyncShift? {
        if film.isTorrent, here?.windows == 0 { return nil }
        guard let s = try await sync.shift(source(film), cues: lines(film), torrent: torrent(film), late: late && here?.late ?? true) else { return nil }
        if film.isTorrent { rate.sure.withLock { $0 = s.ratioLocked } }
        return SyncShift(offset: s.offsetSec, ratio: s.ratio, confidence: s.confidence, windows: s.fitWindowIds ?? [])
    }

    func hash(_ film: SyncRequest) async throws -> (hash: String, size: Int) {
        // Made from the first and the last part.
        if film.isTorrent, here?.whole != true { throw SyncPlayback.Problem("insufficient-data") }
        let h = try await sync.hash(source(film), size: film.size)
        return (h.hash, h.size)
    }

    func speechModel(_ lang: String) async throws -> SpeechModel {
        let m = try await sync.model(lang)
        return SpeechModel(lang: m.language, installed: m.installed, runtime: m.runtimeInstalled, supported: m.supported)
    }

    func transcribe(_ film: SyncRequest, lang: String, count: Int, length: Double?) async throws -> [SyncHeard] {
        try await sync.transcribe(source(film), lang: lang, count: count, length: length).map(\.heard)
    }
}

extension SubtitleSync.Heard {
    var heard: SyncHeard {
        SyncHeard(span: SyncSpan(start: startSec, length: lenSec), lang: lang, words: tokens.map { SyncPhrase(start: $0.t0, end: $0.t1, text: $0.text) })
    }
}
