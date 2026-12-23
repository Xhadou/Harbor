import Foundation

/// Preview pictures of a film from Seekr, with the viewer's own key (lib/seekr.ts): sheets of small
/// pictures, and a WebVTT track saying which of them is when.
public struct SeekrTrack: Sendable, Equatable {
    public struct Tile: Hashable, Sendable {
        public var url: String
        public var x, y, w, h: Double
    }
    struct Cue: Equatable { var start, end: Double; var tile: Tile }

    var cues: [Cue]
    var scale: Double

    public static let base = "https://api.seekr.tv"

    /// What to ask for; nil for a title Seekr couldn't know.
    public static func query(ids: [String], isSeries: Bool, season: Int?, episode: Int?, duration: Double) -> String? {
        let ms = Int((duration * 1000).rounded())
        guard duration.isFinite, ms > 0 else { return nil }
        let imdb = ids.lazy.compactMap { $0.firstMatch(of: /tt\d+/).map { String($0.output) } }.first
        let tmdb = ids.lazy.compactMap { $0.wholeMatch(of: /(?:tmdb:)?(?:(?:movie|tv|series):?)?(\d+)/.ignoresCase()).flatMap { Int($0.output.1) } }.first
        guard let id = imdb.map({ ("imdb_id", $0) }) ?? tmdb.map({ ("tmdb_id", String($0)) }) else { return nil }
        if let season, let episode { return "duration_ms=\(ms)&show_\(id.0)=\(id.1)&season=\(season)&episode=\(episode)" }
        return isSeries ? nil : "duration_ms=\(ms)&\(id.0)=\(id.1)"
    }

    public static func load(_ query: String, key: String, http: HTTPClient) async -> SeekrTrack? {
        guard let found = try? await http.send(HTTPRequest("GET", "\(base)/sprites?\(query)", headers: ["X-API-Key": key])), found.ok, let answer = found.json,
              let track = answer["vtt_url"]?.string, let at = URL(string: track, relativeTo: URL(string: base))?.absoluteURL, at.scheme == "https",
              // The key goes to Seekr's own address only.
              let vtt = try? await http.send(HTTPRequest("GET", at.absoluteString)), vtt.ok else { return nil }
        let cues = parse(vtt.text, base: at)
        return cues.isEmpty ? nil : SeekrTrack(cues: cues, scale: answer["scale"]?.double.flatMap { $0 > 0 ? $0 : nil } ?? 1)
    }

    static func parse(_ text: String, base: URL?) -> [Cue] {
        let lines = text.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        var out: [Cue] = []
        for (i, line) in lines.enumerated() {
            guard let arrow = line.range(of: "-->"), let start = seconds(line[..<arrow.lowerBound]), let end = seconds(line[arrow.upperBound...]), end > start,
                  let payload = lines[(i + 1)...].first(where: { !$0.isEmpty }), !payload.contains("-->"), let tile = tile(payload, base: base) else { continue }
            out.append(Cue(start: start, end: end, tile: tile))
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func seconds(_ s: Substring) -> Double? {
        let parts = s.split(whereSeparator: \.isWhitespace).first?.split(separator: ":").map { Double($0) } ?? []
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    private static func tile(_ s: String, base: URL?) -> Tile? {
        guard let hash = s.lastIndex(of: "#"), s[hash...].hasPrefix("#xywh=") else { return nil }
        let n = s[hash...].dropFirst(6).split(separator: ",").compactMap { Double($0) }
        guard n.count == 4, n[2] > 0, n[3] > 0 else { return nil }
        var plain = base.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: true) }
        plain?.query = nil; plain?.fragment = nil
        guard let url = URL(string: String(s[..<hash]), relativeTo: plain?.url)?.absoluteURL, url.scheme == "https" || url.scheme == "http" else { return nil }
        return Tile(url: url.absoluteString, x: n[0], y: n[1], w: n[2], h: n[3])
    }

    /// The picture for a time of the film; the first and the last reach past their own.
    public func tile(at seconds: Double) -> Tile? {
        guard let first = cues.first, let last = cues.last else { return nil }
        let t = seconds / scale
        if t <= first.start { return first.tile }
        if t >= last.end { return last.tile }
        var low = 0, high = cues.count - 1
        while low <= high {
            let mid = (low + high) / 2, c = cues[mid]
            if t < c.start { high = mid - 1 } else if t >= c.end { low = mid + 1 } else { return c.tile }
        }
        return nil
    }
}
