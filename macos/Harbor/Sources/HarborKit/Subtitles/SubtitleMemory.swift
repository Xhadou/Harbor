import Foundation

/// Which subtitle the viewer chose for a film or an episode (subtitles/subtitle-memory.ts), in the released
/// app's own shape: what it wrote beside is left alone.
public struct SubtitleMemory: Sendable {
    public static let key = "harbor.subtitle.memory.v1"
    static let limit = 500
    let store: any Store

    public init(_ store: any Store) { self.store = store }

    public static func media(_ id: String, season: Int?, episode: Int?) -> String {
        "\(id)|\(season.map(String.init) ?? "")|\(episode.map(String.init) ?? "")"
    }

    private static func part(_ s: String?) -> String {
        JS.lowercased(JS.trim(s ?? "")).split(whereSeparator: \.isWhitespace).joined(separator: " ").take(180)
    }

    /// Names the release without its link, which can hold a sign-in. The same torrent through another
    /// service is the same release.
    public static func stream(infoHash: String?, file: Int?, addon: String? = nil, group: String? = nil, title: String? = nil, source: String? = nil,
                              resolution: String? = nil, size: Int? = nil) -> String? {
        let hash = part(infoHash)
        if !hash.isEmpty { return "torrent:\(hash):\(file.map(String.init) ?? "")" }
        let parts = [addon, group, title, source, resolution].map(part) + [size.flatMap { $0 > 0 ? String($0) : nil } ?? ""]
        return parts.contains { !$0.isEmpty } ? "release:" + parts.joined(separator: "|") : nil
    }

    private var all: JSON.Object { store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.object ?? .init() }

    public func get(_ media: String) -> JSON.Object? { all[media]?.object }

    /// Whether it was chosen for this release: a file fits one, "off" and the film's own tracks all.
    public static func applies(_ choice: JSON.Object, to stream: String?) -> Bool {
        guard choice.string("source")?.isEmpty == false, let stream else { return true }
        return choice.string("streamKey") == stream
    }

    /// The viewer's own file it names, if it is one.
    public static func file(_ choice: JSON.Object) -> String? {
        guard choice.bool("imported") == true, let s = choice.string("source"), !s.isEmpty, !s.contains(/(?i)^(https?|blob|data):/) else { return nil }
        return s
    }

    /// The one found online that it names, to be fetched from where it was.
    public static func online(_ choice: JSON.Object) -> OnlineSubtitle? {
        guard let url = choice.string("source"), url.hasPrefix("http") else { return nil }
        var s = OnlineSubtitle(id: "kept", url: url, lang: choice.string("lang") ?? "", source: .addon)
        s.title = choice.string("title")
        return s
    }

    public func set(_ media: String, _ choice: [(String, JSON)], now: Int = nowMs()) {
        var o = all
        o[media] = .object(JSON.Object(choice.filter { $0.1 != .null } + [("updatedAt", JSON(now))]))
        if o.count > Self.limit {
            let old = o.map { ($0.key, $0.value.object?["updatedAt"]?.double ?? 0) }.sorted { $0.1 > $1.1 }.dropFirst(Self.limit)
            for (k, _) in old { o[k] = nil }
        }
        store.set(JSON.object(o).serialized, for: Self.key)
    }

    public func forget(_ media: String) {
        var o = all
        guard o[media] != nil else { return }
        o[media] = nil
        store.set(JSON.object(o).serialized, for: Self.key)
    }
}
