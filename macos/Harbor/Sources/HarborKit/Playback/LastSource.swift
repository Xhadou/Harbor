import Foundation

/// The source a title was last played from: what a Continue Watching card carries on with.
public struct LastSource: Hashable, Sendable {
    public var videoId: String
    public var url: String
    public var addon: String?
    public var bingeGroup: String?

    public init(videoId: String, url: String, addon: String?, bingeGroup: String?) {
        self.videoId = videoId; self.url = url; self.addon = addon; self.bingeGroup = bingeGroup
    }
}

/// Of a video's streams, the place of the one that carries on from the source last played: the very
/// same link first; else the same release from the same addon (its bingeGroup), which is how the
/// next episode of a show keeps to the release the last one played from. Nothing else counts as
/// carrying on: the caller then shows the list, where the choice is the viewer's.
public func resumePickIndex(_ streams: [Stream], _ last: LastSource?) -> Int? {
    guard let last else { return nil }
    if let i = streams.firstIndex(where: { $0.playable && $0.url == last.url }) { return i }
    return streams.firstIndex { s in
        s.playable && last.bingeGroup != nil && s.bingeGroup == last.bingeGroup && s.addon == last.addon
    }
}

public func resumePick(_ streams: [Stream], _ last: LastSource?) -> Stream? {
    resumePickIndex(streams, last).map { streams[$0] }
}

/// What the list of sources says on the one `resumePick` would carry on with: the source this video
/// was played from, or for another episode of the show, the release the last one played from.
/// Streams are told apart by their place in the list, as two of them can be alike.
public func lastPlayedMark(_ index: Int, in streams: [Stream], last: LastSource?, videoId: String?) -> String? {
    guard let last, index == resumePickIndex(streams, last) else { return nil }
    if streams[index].url == last.url || last.videoId == videoId { return "LAST PLAYED" }
    return "SAME RELEASE AS LAST TIME"
}

/// Each profile's last source per title, on this device: links are this device's addons' own.
public struct SourceMemory: Sendable {
    private let store: any Store
    private let now: @Sendable () -> Int

    private static let maxTitles = 120

    public init(_ store: any Store, now: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }) {
        self.store = store; self.now = now
    }

    private func key(_ profile: String) -> String { "sources.\(profile)" }

    private func read(_ profile: String) -> JSON.Object {
        (try? JSON(parsing: store.string(key(profile)) ?? "{}"))?.object ?? JSON.Object()
    }

    public func get(profile: String, title: String) -> LastSource? {
        guard let o = read(profile)[title]?.object, let v = o["v"]?.text, let u = o["u"]?.text else { return nil }
        return LastSource(videoId: v, url: u, addon: o["a"]?.text, bingeGroup: o["b"]?.text)
    }

    /// The profile was deleted; its links can carry an addon's own key.
    public func forget(_ profile: String) { store.remove(key(profile)) }

    public func put(profile: String, title: String, source: LastSource) {
        var entry: JSON.Object = ["v": .string(source.videoId), "u": .string(source.url)]
        if let a = source.addon { entry["a"] = .string(a) }
        if let b = source.bingeGroup { entry["b"] = .string(b) }
        entry["at"] = JSON(now())
        // The most recent titles only: Continue Watching never holds more than these.
        let all = read(profile).setting([(title, .object(entry))])
        let newest = all.enumerated().sorted { a, b in
            let (x, y) = (a.element.value.object?["at"]?.looseInt ?? 0, b.element.value.object?["at"]?.looseInt ?? 0)
            return (y, a.offset) < (x, b.offset)
        }.prefix(Self.maxTitles)
        var kept = JSON.Object()
        for e in newest { kept[e.element.key] = e.element.value }
        store.set(JSON.object(kept).serialized, for: key(profile))
    }
}
