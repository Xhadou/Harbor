import AppKit
import HarborEngine
import Observation

/// Pictures of the film for the seek bar (use-trickplay.ts), from a second mpv that starts once the
/// film has a lead on the network: a preview must never cost playback its bandwidth.
@MainActor
@Observable
final class SeekPictures {
    /// This film has pictures, or will.
    private(set) var on = false
    private var pictures: [Int: CGImage] = [:]
    @ObservationIgnored private var none: Set<Int> = []
    @ObservationIgnored private var session: Thumbnails.Session?
    @ObservationIgnored private var hearing: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var warming: Task<Void, Never>?
    @ObservationIgnored private var looking = false

    /// A torrent only shows what is already here: reading elsewhere would pull its pieces.
    @ObservationIgnored private var hereOnly = false
    @ObservationIgnored weak var model: PlayerModel?

    private static func bucket(_ s: Double) -> Int { Int((s / 2).rounded()) }

    func open(_ source: OpenedSource, engine: Engine) {
        close()
        on = true
        hereOnly = source.torrent != nil
        hearing = Task { [weak self] in
            guard let session = try? await engine.thumbnails.open(source.url, headers: source.headers) else { self?.on = false; return }
            guard let self, !Task.isCancelled else { return }
            self.session = session
            if !self.hereOnly { try? await session.prepare(); self.warm(session) }
            for await event in engine.events {
                guard !Task.isCancelled else { return }
                if case .thumbnail(let p) = event, p.session == session.id { self.take(p.jpeg, at: p.time) }
            }
        }
    }

    /// Fills in the places round the film, a few seconds at a time and only while playback is well ahead.
    private func warm(_ session: Thumbnails.Session) {
        warming = Task { [weak self] in
            var going = false
            while !Task.isCancelled {
                guard let self, let s = self.model?.state else { return }
                let well = !s.paused && !s.buffering && !s.seeking && s.bufferedAhead >= 5 && !self.looking
                if well != going || well {
                    going = well
                    let near = well ? [10, 20, 30, -10, 60, 90].map { s.position + $0 }.filter { $0 > 0 && $0 < s.duration ?? 0 } : []
                    try? await session.prefetch(near, duration: well ? s.duration : nil)
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func take(_ jpeg: Data?, at seconds: Double) {
        let b = Self.bucket(seconds)
        guard let jpeg, let source = CGImageSourceCreateWithData(jpeg as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            none.insert(b)
            return
        }
        pictures[b] = image
    }

    /// The pointer is here: asked for once it settles, so a sweep over the bar asks for little.
    func look(_ seconds: Double) {
        guard on else { return }
        looking = true
        let b = Self.bucket(seconds)
        if pictures[b] != nil || none.contains(b) { return }
        if hereOnly, let s = model?.state, seconds > s.position + max(0, s.bufferedAhead - 4) || seconds < s.position - 60 { return }
        asking?.cancel()
        asking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled, let session = self?.session else { return }
            if let data = try? await session.picture(at: seconds) { self?.take(data, at: seconds) }
        }
    }

    func rest() { looking = false }

    /// The picture for a time, or the nearest there is while that one is on its way.
    func picture(near seconds: Double) -> CGImage? {
        let b = Self.bucket(seconds)
        if let exact = pictures[b] { return exact }
        for d in 1...15 { if let near = pictures[b - d] ?? pictures[b + d] { return near } }
        return nil
    }

    func close() {
        guard on || session != nil else { return }
        hearing?.cancel(); asking?.cancel(); warming?.cancel()
        session = nil
        on = false
        pictures = [:]
        none = []
        if Engine.shared.isRunning { Task { try? await Engine.shared.thumbnails.stop() } }
    }
}
