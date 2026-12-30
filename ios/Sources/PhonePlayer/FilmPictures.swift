import CMpv
import CoreGraphics
import Foundation
import HarborKit
import ImageIO
import os
import UniformTypeIdentifiers

/// Pictures of a film for its line, from a second mpv that shows nothing and plays nothing: it opens the film
/// beside the player, goes to the nearest key picture and copies that one out. It all happens on a thread of its
/// own, which ends with `stop`. For films `KeyCamera` can't read itself.
public final class FilmPictures: FilmCamera, @unchecked Sendable {
    public let taken: AsyncStream<FilmPicture>
    private let done: AsyncStream<FilmPicture>.Continuation
    private let url: String, headers: [String: String]
    static let spacing = 2.0, wide = 400
    /// As many as this over a film, and no closer than this, in seconds.
    static let most = 63, apart = 30.0

    /// What is still to do. The place somebody looks at goes before all else.
    struct Work: Equatable {
        var asked: Double?
        var places: [Double] = []
        var seen: Set<Int> = []
        var over = false

        static func bucket(_ s: Double) -> Int { Int((s / FilmPictures.spacing).rounded()) }

        /// The next place to go to, and whether somebody waits for it. None is given twice, but what is asked for again.
        mutating func next() -> (at: Double, asked: Bool)? {
            if let a = asked { asked = nil; seen.insert(Self.bucket(a)); return (a, true) }
            while !places.isEmpty {
                let p = places.removeFirst()
                if seen.insert(Self.bucket(p)).inserted { return (p, false) }
            }
            return nil
        }
    }

    private let lock = NSCondition()
    private var work = Work()
    private var began = false

    public init(_ url: String, headers: [String: String]) {
        (self.url, self.headers) = (url, headers)
        (taken, done) = AsyncStream.makeStream()
    }

    deinit { stop() }

    public func open() async -> Bool { true }

    /// The film is opened here, not before: nobody may ever touch the line.
    public func prepare() async { begin() }

    private func begin() {
        lock.withLock {
            guard !began, !work.over else { return }
            began = true
            let shop = Shop(url: url, headers: headers, done: done)
            let thread = Thread { [weak self] in shop.run { self?.answer($0) ?? .over } }
            thread.name = "harbor.film.pictures"
            thread.qualityOfService = .utility
            thread.start()
        }
    }

    public func picture(at seconds: Double) async -> Data? {
        begin()
        lock.withLock { work.asked = seconds; lock.signal() }
        return nil
    }

    public func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async {
        if !places.isEmpty { begin() }
        let all = places + (places.isEmpty ? [] : duration.map { PicturePlaces.spread(over: $0, most: Self.most, apart: Self.apart) } ?? [])
        lock.withLock { work.places = all; lock.signal() }
    }

    public func know(_ places: Set<Int>) { lock.withLock { work.seen.formUnion(places) } }

    public func stop() {
        lock.withLock { work.over = true; lock.signal() }
        done.finish()
    }

    /// The thread wants the next place, or only to know whether somebody waits for another, or gives one back.
    enum Ask { case wait, look, back(Double) }
    enum Next { case go(Double), nothing, over }

    private func answer(_ ask: Ask) -> Next {
        lock.withLock {
            switch ask {
            case .look: return work.over ? .over : work.asked.map { .go($0) } ?? .nothing
            case .back(let at): work.seen.remove(Work.bucket(at)); return .nothing
            case .wait: break
            }
            while !work.over {
                if let n = work.next() { return .go(n.at) }
                // Now and then it looks whether its owner is still there.
                if !lock.wait(until: Date(timeIntervalSinceNow: 5)) { return .nothing }
            }
            return .over
        }
    }

    /// The thread's own side. It holds nothing of the owner, so that one can go.
    private struct Shop {
        let url: String, headers: [String: String], done: AsyncStream<FilmPicture>.Continuation
        private static let log = Logger(subsystem: "app.harbor.phone", category: "pictures")

        func run(_ next: (Ask) -> Next) {
            var tries = 0
            while tries < 3 {
                guard let h = open() else { return }
                let opened = loaded(h, next)
                if opened == true { serve(h, next) }
                mpv_terminate_destroy(h)
                // Over, or served to its end.
                if opened != false { return }
                tries += 1
                for _ in 0..<(tries * 20) { if case .over = next(.look) { return }; Thread.sleep(forTimeInterval: 0.25) }
            }
        }

        private func open() -> OpaquePointer? {
            guard let h = mpv_create() else { return nil }
            let (agent, fields) = StreamSetup.http(headers)
            for (k, v) in [
                ("config", "no"), ("terminal", "no"), ("load-scripts", "no"), ("ytdl", "no"), ("idle", "yes"), ("vo", "null"), ("ao", "null"), ("aid", "no"), ("sid", "no"),
                ("pause", "yes"), ("keep-open", "yes"), ("hr-seek", "no"), ("sub-auto", "no"), ("audio-file-auto", "no"), ("cover-art-auto", "no"),
                // What was read is kept, and nothing is read ahead for one picture.
                ("cache", "yes"), ("cache-on-disk", "no"), ("cache-secs", "0"), ("demuxer-readahead-secs", "0"), ("cache-pause", "no"), ("demuxer-max-bytes", "16MiB"), ("demuxer-max-back-bytes", "4MiB"),
                // One picture at a time: threads by the frame would first want the ones after it.
                ("hwdec", "no"), ("vd-lavc-threads", "1"), ("vd-lavc-skiploopfilter", "all"), ("vf", Self.filter(hdr: false)),
                ("network-timeout", "15"), ("curl-enabled", "no"), ("user-agent", agent), ("http-header-fields", fields.joined(separator: ",")),
            ] { if mpv_set_option_string(h, k, v) < 0 { Self.log.notice("mpv has no \(k, privacy: .public)") } }
            guard mpv_initialize(h) >= 0 else { mpv_terminate_destroy(h); return nil }
            _ = MPVCore.withCStrings(["loadfile", url]) { mpv_command(h, $0) }
            return h
        }

        /// A film in high range is brought down to what a small picture can show, its highlights with it.
        private static func filter(hdr: Bool) -> String {
            "scale=\(wide):-2" + (hdr ? ":out_transfer=bt709:out_primaries=bt709:out_color_matrix=bt709:out_range=tv:intent=perceptual,format=yuv420p" : "")
        }

        /// Waits for `wanted`. False when it doesn't come, nil when nobody wants anything more.
        private func await_(_ wanted: mpv_event_id, _ h: OpaquePointer, seconds: Double, _ next: (Ask) -> Next, gives: (Double) -> Bool = { _ in false }) -> Bool? {
            let end = Date(timeIntervalSinceNow: seconds)
            while Date() < end {
                guard let e = mpv_wait_event(h, 0.1)?.pointee else { return false }
                if e.event_id == wanted { return true }
                if e.event_id == MPV_EVENT_END_FILE || e.event_id == MPV_EVENT_SHUTDOWN { return false }
                switch next(.look) {
                case .over: return nil
                case .go(let other): if gives(other) { return false }
                case .nothing: break
                }
            }
            return false
        }

        private func loaded(_ h: OpaquePointer, _ next: (Ask) -> Next) -> Bool? { await_(MPV_EVENT_PLAYBACK_RESTART, h, seconds: 30, next) }

        private func serve(_ h: OpaquePointer, _ next: (Ask) -> Next) {
            // PQ and HLG want another filter; the picture that is up was made without it.
            if let c = mpv_get_property_string(h, "video-params/gamma") {
                if ["pq", "hlg"].contains(String(cString: c)) { mpv_set_property_string(h, "vf", Self.filter(hdr: true)) }
                mpv_free(c)
            }
            var broken = 0
            while broken < 4 {
                switch next(.wait) {
                case .over: return
                case .nothing: continue
                case .go(let at):
                    guard let there = go(to: at, h, next) else { return }
                    // Left for one that somebody waits for: its turn may come again.
                    if there == .left { _ = next(.back(at)); continue }
                    let picture = there == .there ? copy(h) : nil
                    broken = picture == nil ? broken + 1 : 0
                    done.yield(FilmPicture(Double(Work.bucket(at)) * spacing, picture))
                }
            }
        }

        private enum Way { case there, not, left }

        private func go(to at: Double, _ h: OpaquePointer, _ next: (Ask) -> Next) -> Way? {
            while let e = mpv_wait_event(h, 0)?.pointee, e.event_id != MPV_EVENT_NONE {}
            guard MPVCore.withCStrings(["seek", String(format: "%.3f", at), "absolute+keyframes"], { mpv_command(h, $0) }) >= 0 else { return .not }
            var left = false
            let away: (Double) -> Bool = { other in left = abs(other - at) > 30; return left }
            // The end of a seek before this one is no sign: first this one has to begin.
            for sign in [MPV_EVENT_SEEK, MPV_EVENT_PLAYBACK_RESTART] {
                guard let came = await_(sign, h, seconds: 10, next, gives: away) else { return nil }
                if !came { return left ? .left : .not }
            }
            return .there
        }

        private func copy(_ h: OpaquePointer) -> Data? {
            var answer = mpv_node()
            let status = MPVCore.withCStrings(["screenshot-raw", "video"]) { mpv_command_ret(h, $0, &answer) }
            guard status >= 0 else { return nil }
            defer { mpv_free_node_contents(&answer) }
            guard answer.format == MPV_FORMAT_NODE_MAP, let list = answer.u.list?.pointee, let keys = list.keys, let values = list.values else { return nil }
            var w = 0, h = 0, stride = 0, bytes: mpv_byte_array?
            for i in 0..<Int(list.num) {
                switch keys[i].map({ String(cString: $0) }) {
                case "w": w = Int(values[i].u.int64)
                case "h": h = Int(values[i].u.int64)
                case "stride": stride = Int(values[i].u.int64)
                case "data": bytes = values[i].u.ba?.pointee
                default: break
                }
            }
            // bgr0, as mpv gives it.
            guard w > 0, h > 0, let bytes, let from = bytes.data, bytes.size >= stride * h,
                  let provider = CGDataProvider(data: Data(bytes: from, count: stride * h) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride, space: space,
                                      bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)], provider: provider,
                                      decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
            let out = NSMutableData()
            guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
            return CGImageDestinationFinalize(to) ? out as Data : nil
        }
    }
}
