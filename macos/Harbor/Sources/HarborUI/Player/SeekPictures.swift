import Foundation
import HarborEngine
import HarborKit
import ImageIO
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

    // Seekr's sheets come first, where the viewer has a key for them (use-seekr.ts).
    private var track: SeekrTrack?
    private var sheets: [String: CGImage] = [:]
    @ObservationIgnored private var fetching: Set<String> = []
    @ObservationIgnored private var seekr: Task<Void, Never>?
    @ObservationIgnored private var asked: (query: String, key: String, http: HTTPClient, at: Date)?

    /// There is a picture for the card, or one may come.
    var shows: Bool { on || track != nil }

    func ask(seekr query: String?, key: String?, http: HTTPClient) {
        seekr?.cancel()
        track = nil; sheets = [:]; fetching = []; asked = nil
        guard let query, let key, !key.isEmpty else { return }
        asked = (query, key, http, .now)
        seekr = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let found = await SeekrTrack.load(query, key: key, http: http), !Task.isCancelled else { return }
            self?.track = found
        }
    }

    private func sheet(_ url: String) {
        guard sheets[url] == nil, let asked, fetching.insert(url).inserted else { return }
        Task { [weak self] in
            let answer = try? await asked.http.send(HTTPRequest("GET", url))
            guard let self, self.track != nil else { return }
            if let answer, answer.ok, let source = CGImageSourceCreateWithData(answer.body as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                self.sheets[url] = image
            } else if Date().timeIntervalSince(asked.at) > 20 {
                // Its addresses are signed for a while only.
                self.ask(seekr: asked.query, key: asked.key, http: asked.http)
            }
        }
    }

    private static func bucket(_ s: Double) -> Int { Int((s / 2).rounded()) }

    func open(_ source: OpenedSource, engine: Engine) {
        stop()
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
        if let tile = track?.tile(at: seconds) { return sheet(tile.url) }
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
        if let t = track?.tile(at: seconds), let s = sheets[t.url] { return s.cropping(to: CGRect(x: t.x, y: t.y, width: t.w, height: t.h)) }
        let b = Self.bucket(seconds)
        if let exact = pictures[b] { return exact }
        for d in 1...15 { if let near = pictures[b - d] ?? pictures[b + d] { return near } }
        return nil
    }

    func close() {
        ask(seekr: nil, key: nil, http: URLSessionHTTP())
        stop()
    }

    private func stop() {
        guard on || session != nil else { return }
        hearing?.cancel(); asking?.cancel(); warming?.cancel()
        session = nil
        on = false
        pictures = [:]
        none = []
        if Engine.shared.isRunning { Task { try? await Engine.shared.thumbnails.stop() } }
    }
}
