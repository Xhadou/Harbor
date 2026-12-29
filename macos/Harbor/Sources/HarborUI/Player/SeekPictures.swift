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
    /// Where the pointer is on the bar.
    @ObservationIgnored private var looking: Double?

    @ObservationIgnored private var torrent = false
    @ObservationIgnored private var local = false
    /// A torrent only shows what is already here: reading elsewhere would pull its pieces.
    private var hereOnly: Bool { torrent && (model?.hereAlready ?? 0) < 0.999 }
    @ObservationIgnored weak var model: PlayerModel?

    /// The pictures the last films had, and this one's name there.
    private static let shelf = PictureShelf(AppPaths.caches.appending(path: "SeekPictures"))
    @ObservationIgnored private var film: String?

    // Seekr's sheets come first, where the viewer has a key for them (use-seekr.ts).
    private var track: SeekrTrack?
    private var sheets: [String: CGImage] = [:]
    @ObservationIgnored private var fetching: Set<String> = []
    @ObservationIgnored private var seekr: Task<Void, Never>?
    @ObservationIgnored private var asked: (query: String, key: String, http: HTTPClient, at: Date)?

    /// There is a picture for the card, or one may come.
    var shows: Bool { on || track != nil || !pictures.isEmpty }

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

    /// What an earlier time left of this film, there before anything is read of it.
    func recall(_ request: PlaybackRequest, duration: Double) {
        let name = PictureShelf.name(title: request.title.id, video: request.videoId, duration: duration)
        guard film != name else { return }
        film = name
        Task { [weak self] in
            let kept = await Self.shelf.pictures(of: name)
            let images = await Task.detached(priority: .userInitiated) { kept.compactMapValues(Self.image) }.value
            guard let self, self.film == name else { return }
            self.pictures.merge(images) { new, _ in new }
        }
    }

    func open(_ source: OpenedSource, engine: Engine) {
        close(keeping: true)
        on = true
        torrent = source.torrent != nil
        local = !source.url.hasPrefix("http")
        hearing = Task { [weak self] in
            guard let session = try? await engine.thumbnails.open(source.url, headers: source.headers) else { self?.on = false; return }
            guard let self, !Task.isCancelled else { return }
            self.session = session
            if !self.hereOnly { try? await session.prepare() }
            self.warm(session)
            for await event in engine.events {
                guard !Task.isCancelled else { return }
                if case .thumbnail(let p) = event, p.session == session.id { self.take(p.jpeg, at: p.time) }
            }
        }
    }

    /// Fills in the places round the pointer or the film, then the whole film, only while playback is well ahead.
    private func warm(_ session: Thumbnails.Session) {
        warming = Task { [weak self] in
            var going = false
            while !Task.isCancelled {
                guard let self, let s = self.model?.state else { return }
                let length = s.duration ?? 0, here = self.hereOnly
                let well = !s.buffering && !s.seeking && length > 0 && (s.bufferedAhead >= 5 || self.local)
                if well != going || well {
                    going = well
                    let range = here ? max(0, s.position - 60)...min(length, s.position + max(0, s.bufferedAhead - 4)) : 0...length
                    let missing = PicturePlaces.near(self.looking ?? s.position, pointed: self.looking != nil, within: range)
                        .filter { self.pictures[Self.bucket($0)] == nil && !self.none.contains(Self.bucket($0)) }
                    // An empty list means stop: a place it has is as good as none.
                    let near = !well ? [] : missing.isEmpty ? [s.position] : missing
                    try? await session.prefetch(near, duration: well && !here ? length : nil, helpers: here ? 0 : self.local ? 1 : 2)
                }
                try? await Task.sleep(for: .seconds(self.looking == nil ? 3 : 1))
            }
        }
    }

    private func take(_ jpeg: Data?, at seconds: Double) {
        let b = Self.bucket(seconds)
        guard let jpeg, let image = Self.image(jpeg) else {
            none.insert(b)
            return
        }
        pictures[b] = image
        if let film { Task { await Self.shelf.keep(jpeg, at: b, of: film) } }
    }

    nonisolated private static func image(_ jpeg: Data) -> CGImage? {
        CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
    }

    /// The pointer is here: asked for once it settles, so a sweep over the bar asks for little.
    func look(_ seconds: Double) {
        if let tile = track?.tile(at: seconds) { return sheet(tile.url) }
        guard on else { return }
        looking = seconds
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

    func rest() { looking = nil }

    /// The picture for a time, or the nearest there is while that one is on its way: `far` when that is another scene's.
    func picture(near seconds: Double) -> (image: CGImage, far: Bool)? {
        if let t = track?.tile(at: seconds), let s = sheets[t.url], let tile = s.cropping(to: CGRect(x: t.x, y: t.y, width: t.w, height: t.h)) { return (tile, false) }
        let b = Self.bucket(seconds)
        if let exact = pictures[b] { return (exact, false) }
        guard let near = PicturePlaces.nearest(to: b, in: pictures.keys), let image = pictures[near] else { return nil }
        return (image, abs(near - b) > 8 && !none.contains(b))
    }

    func close() {
        ask(seekr: nil, key: nil, http: URLSessionHTTP())
        close(keeping: false)
    }

    /// `keeping`: the same film goes on, and what was recalled of it.
    private func close(keeping: Bool) {
        if !keeping { film = nil; pictures = [:]; looking = nil }
        guard on || session != nil else { return }
        hearing?.cancel(); asking?.cancel(); warming?.cancel()
        session = nil
        on = false
        none = []
        if Engine.shared.isRunning { Task { try? await Engine.shared.thumbnails.stop() } }
    }
}
