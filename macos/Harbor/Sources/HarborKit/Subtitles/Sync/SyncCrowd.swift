import CryptoKit
import Foundation

/// Corrections other people's players found for the same subtitle, kept by a server the viewer names
/// in Settings; without one nothing is asked or told (autosync/crowd-db.ts). The server gets a hash of
/// the lines' times, the film's length and hash, never what is watched or by whom.
public struct SyncCrowd: Sendable {
    let base: String
    let http: any SubtitleHTTP
    let memory: Memory

    /// Answers kept a few minutes, so opening the film again asks nothing.
    public actor Memory {
        private var kept: [String: (until: Date, hit: SyncCrowdHit?)] = [:]
        public init() {}
        func get(_ k: String) -> SyncCrowdHit?? { kept[k].flatMap { $0.until > .now ? .some($0.hit) : nil } }
        func put(_ k: String, _ hit: SyncCrowdHit?) { kept[k] = (.now + (hit == nil ? 300 : 600), hit) }
    }

    public init?(settings: JSON.Object?, http: any SubtitleHTTP, memory: Memory) {
        let url = JS.trim(settings?["communitySyncUrl"]?.string ?? "")
        guard !url.isEmpty, settings?["communitySyncOptOut"]?.bool != true else { return nil }
        base = String(url.reversed().drop { $0 == "/" }.reversed())
        self.http = http; self.memory = memory
    }

    static func hash(_ cues: [SubCue]) -> String? {
        let t = cues.filter { $0.start.isFinite && $0.end.isFinite }.map { (JS.round($0.start * 100) * 10, JS.round($0.end * 100) * 10) }
        guard t.count >= 8 else { return nil }
        let s = t.stableSorted({ $0.0 }, { $0.1 }).map { "\(JS.string($0.0))-\(JS.string($0.1))" }.joined(separator: ";")
        return SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func hit(_ o: JSON.Object) -> SyncCrowdHit? {
        guard let tier = o["tier"]?.string, ["A", "B", "C"].contains(tier), let offset = o["offsetMs"]?.looseDouble, offset.isFinite else { return nil }
        let ratio = o["ratio"].flatMap { $0 == .null ? nil : $0.looseDouble ?? .nan } ?? 1, sure = SyncMath.unit(o["confidence"]?.looseDouble ?? 0)
        guard ratio.isFinite, sure > 0 else { return nil }
        let points = (o["anchors"]?.array ?? []).compactMap { a -> (Double, Double)? in
            guard let a = a.array, a.count >= 2, let x = a[0].double, let y = a[1].double, x.isFinite, y.isFinite else { return nil }
            return (x, y)
        }.stableSorted({ $0.0 })
        var t = SyncTransform.affine(offset: offset / 1000, ratio: ratio)
        if points.count >= 2 {
            var s: [SyncTransform.Segment] = points[0].0 > 0 ? [.init(from: 0, to: points[0].0 / 1000, offset: points[0].1 / 1000, ratio: 1)] : []
            for (a, b) in zip(points, points.dropFirst()) where b.0 > a.0 {
                let slope = (b.1 - a.1) / (b.0 - a.0)
                s.append(.init(from: a.0 / 1000, to: b.0 / 1000, offset: (a.1 - slope * a.0) / 1000, ratio: 1 + slope))
            }
            t = .piecewise(s + [.init(from: points.last!.0 / 1000, to: .infinity, offset: points.last!.1 / 1000, ratio: 1)])
        }
        return SyncCrowdHit(transform: t, raw: sure, votes: Int(max(0, JS.round(o["votes"]?.looseDouble ?? 0))), tier: tier)
    }

    public func look(_ film: SyncRequest) async -> SyncCrowdHit? {
        guard let sub = Self.hash(film.cues) else { return nil }
        let ms = JS.round(film.duration * 1000), key = "\(base)|\(sub)|\(ms)|\(film.hash ?? "")"
        if let have = await memory.get(key) { return have }
        var url = "\(base)/api/v1/lookup?sub=\(sub)"
        if ms.isFinite, ms > 0 { url += "&dur=\(JS.string(ms))" }
        if let h = film.hash { url += "&mh=\(h)" }
        guard let r = await ask(HTTPRequest("GET", url), 4) else { return nil }
        let hit = r.status == 204 || !r.ok ? nil : r.json?.object.flatMap(Self.hit)
        await memory.put(key, hit)
        return hit
    }

    /// What to tell the server of a correction that proved right; nil where it isn't sure or plain enough.
    static func report(_ film: SyncRequest, _ t: SyncTransform, sure: Double) -> JSON? {
        guard sure.isFinite, sure >= 0.85, film.duration.isFinite, film.duration >= 60, case .affine(let offset, let ratio) = t, abs(JS.round(offset * 1000)) <= 60_000,
              (0.8...1.25).contains(ratio), let sub = hash(film.cues) else { return nil }
        var o: [(String, JSON)] = [("subTimelineHash", .string(sub)), ("durationMs", JSON(JS.round(film.duration * 1000))),
                                   ("offsetMs", JSON(JS.round(offset * 1000))), ("ratio", JSON(ratio)), ("confidence", JSON(min(1, sure)))]
        if let h = film.hash, h.wholeMatch(of: /[0-9a-f]{16}/) != nil { o.append(("moviehash", .string(h))) }
        if let i = film.imdb, i.wholeMatch(of: /tt\d{6,9}/) != nil { o.append(("imdbId", .string(i))) }
        return .object(JSON.Object(o))
    }

    public func report(_ film: SyncRequest, _ t: SyncTransform, sure: Double) async {
        guard let body = Self.report(film, t, sure: sure) else { return }
        _ = await ask(.json("POST", base + "/api/v1/report", body), 8)
    }

    public func feedback(_ cues: [SubCue], good: Bool) async {
        guard let sub = Self.hash(cues) else { return }
        _ = await ask(.json("POST", base + "/api/v1/feedback", ["subTimelineHash": .string(sub), "good": .bool(good)]), 8)
    }

    private func ask(_ r: HTTPRequest, _ timeout: Double) async -> SubtitleAnswer? {
        var r = r
        r.headers["Accept"] = "application/json"
        r.headers["User-Agent"] = "Harbor autosync"
        // The viewer's own server may well stand in their own network.
        return try? await http.get(r, timeout: timeout, limit: 1 << 20, local: true)
    }
}
