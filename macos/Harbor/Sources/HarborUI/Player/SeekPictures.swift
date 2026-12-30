import Foundation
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
    @ObservationIgnored private var camera: (any FilmCamera)?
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
    private static let shelf: PictureShelf = {
        // What the first way of taking them left: small, and black ones among them.
        try? FileManager.default.removeItem(at: AppPaths.caches.appending(path: "SeekPictures"))
        return PictureShelf(AppPaths.caches.appending(path: "FilmPictures"))
    }()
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

    nonisolated private static func bucket(_ s: Double) -> Int { Int((s / 2).rounded()) }
    /// The place whose picture stands for a time.
    private func bucket(for s: Double) -> Int { Self.bucket(camera?.place(for: s) ?? s) }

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
            self.camera?.know(Set(images.keys))
        }
    }

    func open(_ source: OpenedSource, camera: any FilmCamera) {
        close(keeping: true)
        on = true
        self.camera = camera
        camera.know(Set(pictures.keys))
        torrent = source.torrent != nil
        local = !source.url.hasPrefix("http")
        hearing = Task { [weak self] in
            guard await camera.open() else { if self?.camera === camera { self?.on = false }; return }
            guard !Task.isCancelled, let here = self?.hereOnly else { return }
            if !here { await camera.prepare() }
            self?.warm(camera)
            for await p in camera.taken {
                guard !Task.isCancelled, let self else { return }
                self.take(p.jpeg, at: p.seconds)
            }
        }
    }

    /// Fills in the places round the pointer or the film, then the whole film, only while playback is well ahead.
    private func warm(_ camera: any FilmCamera) {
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
                        .filter { let b = self.bucket(for: $0); return self.pictures[b] == nil && !self.none.contains(b) }
                    // An empty list means stop: a place it has is as good as none.
                    let near = !well ? [] : missing.isEmpty ? [s.position] : missing
                    await camera.prefetch(near, pointed: self.looking != nil, duration: well && !here ? length : nil, helpers: here ? 0 : self.local ? 1 : s.bufferedAhead >= 15 ? 4 : 1)
                }
                // Until it has begun it looks often: the pictures are to be there before anybody wants one.
                try? await Task.sleep(for: .seconds(!going ? 0.3 : self.looking == nil ? 2 : 0.5))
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

    /// Unpacked into plain dots here and now, or the first time it is shown would have to wait for it.
    nonisolated static func image(_ jpeg: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil), let packed = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let place = CGContext(data: nil, width: packed.width, height: packed.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        place.draw(packed, in: CGRect(x: 0, y: 0, width: packed.width, height: packed.height))
        return place.makeImage()
    }

    /// The pointer is here: asked for once it settles, so a sweep over the bar asks for little.
    func look(_ seconds: Double) {
        if let tile = track?.tile(at: seconds) { return sheet(tile.url) }
        guard on else { return }
        looking = seconds
        let b = bucket(for: seconds)
        if pictures[b] != nil || none.contains(b) { return }
        if hereOnly, let s = model?.state, seconds > s.position + max(0, s.bufferedAhead - 4) || seconds < s.position - 60 { return }
        asking?.cancel()
        asking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(25))
            guard !Task.isCancelled, let camera = self?.camera else { return }
            if let data = await camera.picture(at: seconds) { self?.take(data, at: seconds) }
        }
    }

    func rest() { looking = nil }

    /// The picture for a time, or the nearest there is while that one is on its way.
    func picture(near seconds: Double) -> CGImage? {
        if let t = track?.tile(at: seconds), let s = sheets[t.url], let tile = s.cropping(to: CGRect(x: t.x, y: t.y, width: t.w, height: t.h)) { return tile }
        let b = bucket(for: seconds)
        return pictures[b] ?? PicturePlaces.nearest(to: b, in: pictures.keys).flatMap { pictures[$0] }
    }

    func close() {
        ask(seekr: nil, key: nil, http: URLSessionHTTP())
        close(keeping: false)
    }

    /// `keeping`: the same film goes on, and what was recalled of it.
    private func close(keeping: Bool) {
        if !keeping { film = nil; pictures = [:]; looking = nil }
        guard on || camera != nil else { return }
        hearing?.cancel(); asking?.cancel(); warming?.cancel()
        camera?.stop()
        camera = nil
        on = false
        none = []
    }
}
