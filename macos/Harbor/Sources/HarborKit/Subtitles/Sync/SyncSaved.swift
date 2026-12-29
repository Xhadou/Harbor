import Foundation

/// Corrections the viewer kept, by film, sound and subtitle, for the next time the same three meet
/// (autosync/persistence.ts). Only times and fingerprints: no lines, no addresses.
public struct SyncSaved: Sendable {
    public struct Entry: Equatable, Sendable {
        public var id, media, audio, subtitle: String
        public var transform: SyncTransform
        /// Where it was measured, when it is only known to hold for that scene.
        public var focus: Double?
        public var verified: Bool
        public var embedded: Bool
        public var at: Int

        /// A scene's correction only near that scene.
        public func holds(at position: Double) -> Bool { focus.map { position.isFinite && abs(position - $0) <= 90 } ?? true }
    }

    static let key = "harbor.subtitle.autosync.v1"
    private static let most = 200
    let store: any Store

    public init(_ store: any Store) { self.store = store }

    /// What a film's file is known by. Not only the episode: another release has other times.
    public static func media(_ id: String, season: Int?, episode: Int?, infoHash: String?, file: Int?, release: (addon: String?, name: String, size: Int?)?, url: String) -> String {
        func n(_ i: Int?) -> JSON { i.map { JSON($0) } ?? .null }
        let source: [JSON] = if let infoHash, !infoHash.isEmpty { [.string("torrent"), .string(infoHash.lowercased()), n(file ?? 0)] }
            else if let r = release, r.addon != nil || r.size != nil { [.string("release"), JSON(r.addon), .string(r.name), n(r.size), .string(url)] }
            else { [.string("url"), .string(url)] }
        return JSON.array([.string(id), n(season), n(episode), .array(source)]).serialized
    }

    public static func audio(_ index: Int, lang: String?, codec: String?, title: String?) -> String {
        JSON.array([JSON(index)] + [lang, codec, title].map { JSON($0) }).serialized
    }

    /// Two FNV-1a hashes from different seeds, over UTF-16 as JavaScript counts it.
    struct Fingerprint {
        private var a: UInt32 = 0x811C_9DC5, b: UInt32 = 0x9E37_79B9
        private mutating func add(_ n: UInt32) { a = (a ^ n) &* 0x0100_0193; b = (b ^ n) &* 0x0100_0193 }
        mutating func add(_ s: String) { for u in s.utf16 { add(UInt32(u)) } }
        mutating func end() { add(255) }
        var text: String { String(a, radix: 16) + ":" + String(b, radix: 16) }

        static func of(_ s: String) -> String { var f = Fingerprint(); f.add(s); return f.text }
        static func of(_ cues: [SubCue]) -> String {
            var f = Fingerprint()
            for c in cues {
                for s in [JS.string(JS.round(c.start * 1000)), JS.string(JS.round(c.end * 1000)), c.text] { f.add(s); f.end() }
            }
            return "\(cues.count):\(f.text)"
        }
    }

    // MARK: Reading and writing

    private static func isValid(_ t: SyncTransform) -> Bool {
        func ok(_ o: Double, _ r: Double) -> Bool { o.isFinite && abs(o) <= 600 && (0.5...1.5).contains(r) }
        switch t {
        case .affine(let o, let r): return ok(o, r)
        case .piecewise(let s): return (1...100).contains(s.count) && s.allSatisfy { $0.from.isFinite && !$0.to.isNaN && $0.to > $0.from && ok($0.offset, $0.ratio) }
        }
    }

    static func entry(_ o: JSON.Object) -> Entry? {
        guard let id = o["id"]?.string, let m = o["mediaHash"]?.string, let a = o["audioHash"]?.string, let s = o["subtitleHash"]?.string, let scope = o["scope"]?.string,
              let verified = o["verified"]?.bool, let at = o["updatedAt"]?.double, let t = o["transform"]?.object.flatMap(transform), isValid(t) else { return nil }
        let focus = o["focusSec"]?.double, embedded = o["embeddedReference"]?.bool == true
        guard scope == "episode" || scope == "scene" && focus.map({ $0 >= 0 }) == true, !embedded || o["embeddedTimingVersion"]?.double == 2 else { return nil }
        return Entry(id: id, media: m, audio: a, subtitle: s, transform: t, focus: scope == "scene" ? focus : nil, verified: verified, embedded: embedded, at: Int(at))
    }

    static func transform(_ o: JSON.Object) -> SyncTransform? {
        func n(_ o: JSON.Object, _ k: String) -> Double? { o[k]?.double ?? (k == "toSec" && o[k]?.string == "+Infinity" ? .infinity : nil) }
        switch o["kind"]?.string {
        case "affine": return n(o, "offsetSec").flatMap { off in n(o, "ratio").map { .affine(offset: off, ratio: $0) } }
        case "piecewise":
            let s = (o["segments"]?.array ?? []).map { j -> SyncTransform.Segment? in
                guard let o = j.object, let f = n(o, "fromSec"), let t = n(o, "toSec"), let off = n(o, "offsetSec"), let r = n(o, "ratio") else { return nil }
                return .init(from: f, to: t, offset: off, ratio: r)
            }
            return s.contains { $0 == nil } ? nil : .piecewise(s.compactMap(\.self))
        default: return nil
        }
    }

    static func json(_ t: SyncTransform) -> JSON {
        switch t {
        case .affine(let o, let r): ["kind": "affine", "offsetSec": JSON(o), "ratio": JSON(r)]
        case .piecewise(let s): ["kind": "piecewise", "segments": .array(s.map {
            ["fromSec": JSON($0.from), "toSec": $0.to == .infinity ? "+Infinity" : JSON($0.to), "offsetSec": JSON($0.offset), "ratio": JSON($0.ratio)]
        })]
        }
    }

    private static func json(_ e: Entry) -> JSON {
        var o: JSON.Object = JSON.Object([("id", .string(e.id)), ("mediaHash", .string(e.media)), ("audioHash", .string(e.audio)), ("subtitleHash", .string(e.subtitle)),
                                          ("transform", json(e.transform)), ("scope", e.focus == nil ? "episode" : "scene"), ("focusSec", e.focus.map { JSON($0) } ?? .null),
                                          ("verified", .bool(e.verified)), ("embeddedReference", .bool(e.embedded))])
        if e.embedded { o["embeddedTimingVersion"] = 2 }
        o["updatedAt"] = JSON(e.at)
        return .object(o)
    }

    public var all: [Entry] { (store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { $0.object.flatMap(Self.entry) } }

    private func write(_ e: [Entry]) { store.set(JSON.array(e.stableSorted({ -Double($0.at) }).prefix(Self.most).map(Self.json)).serialized, for: Self.key) }

    public func has(media: String, audio: String) -> Bool {
        let m = Fingerprint.of(media), a = Fingerprint.of(audio)
        return all.contains { $0.media == m && $0.audio == a }
    }

    public func find(media: String, audio: String, cues: [SubCue]) -> Entry? {
        guard cues.count >= 4 else { return nil }
        let m = Fingerprint.of(media), a = Fingerprint.of(audio), s = Fingerprint.of(cues)
        return all.first { $0.media == m && $0.audio == a && $0.subtitle == s }
    }

    /// Its id, to be forgotten by.
    @discardableResult
    public func keep(media: String, audio: String, cues: [SubCue], _ t: SyncTransform, focus: Double?, verified: Bool, embedded: Bool, now: Int = nowMs()) -> String? {
        guard cues.count >= 4, Self.isValid(t), focus.map({ $0.isFinite && $0 >= 0 }) ?? true else { return nil }
        let m = Fingerprint.of(media), a = Fingerprint.of(audio), s = Fingerprint.of(cues), id = "\(m):\(a):\(s)"
        write(all.filter { $0.id != id } + [Entry(id: id, media: m, audio: a, subtitle: s, transform: t, focus: focus, verified: verified, embedded: embedded, at: now)])
        return id
    }

    public func forget(_ id: String?) {
        let have = all
        if let id, have.contains(where: { $0.id == id }) { write(have.filter { $0.id != id }) }
    }
}
