import Foundation

// What Settings shows of a connected tracker beside its name: since when, and the person's picture
// (trakt/profile.ts, simkl/profile.ts, mal/profile.ts, anilist/queries.ts).

extension Trackers {
    /// When the sign-in the profile uses was made, in ms. Simkl's shape doesn't say.
    public func since(_ profile: String, _ t: Tracker) -> Int? {
        guard session(profile, t) != nil, let o = kept(serving(profile, t), t.key).flatMap({ try? JSON(parsing: $0) })?.object,
              let at = o["createdAt"]?.looseInt, at > 0 else { return nil }
        return t == .trakt ? at * 1000 : at
    }

    /// The picture the person has there; nil when there is none, or it couldn't be asked for.
    public func face(_ profile: String, _ t: Tracker) async -> String? {
        let raw: String?
        switch t {
        case .trakt: raw = try? await ask(profile, t, "GET", "/users/me?extended=full")?["images"]?["avatar"]?["full"]?.content
        case .simkl: raw = try? await ask(profile, t, "POST", "/users/settings", json: .object([:]))?["user"]?["avatar"]?.content
        case .mal: raw = try? await ask(profile, t, "GET", "/users/@me")?["picture"]?.content
        case .aniList:
            let a = try? await ask(profile, t, "POST", "", json: ["query": "query { Viewer { avatar { large medium } } }"])?["data"]?["Viewer"]?["avatar"]
            raw = a?["large"]?.content ?? a?["medium"]?.content
        }
        return trackerFace(raw)
    }
}

/// An address to load the picture from; Trakt's may come without its scheme (normalizeAvatarUrl).
func trackerFace(_ raw: String?) -> String? {
    guard let url = raw?.trimmed, !url.isEmpty else { return nil }
    if url.hasPrefix("//") { return "https:" + url }
    if url.hasPrefix("http://") { return "https://" + url.dropFirst(7) }
    if url.hasPrefix("https://") { return url }
    return url.wholeMatch(of: /(?i)[a-z0-9.-]+\.[a-z]{2,}\/.*/) != nil ? "https://" + url : nil
}

/// How long ago, as its page says it (`sessionAge`): the words, and the number in them.
public func trackerAge(_ since: Int, now: Int = nowMs()) -> (text: String, n: Int) {
    let days = Int((Double(now - since) / 86_400_000).rounded(.down))
    if days < 1 { return (trKey("today"), 0) }
    if days < 30 { return (days == 1 ? trKey("{n} day ago") : trKey("{n} days ago"), days) }
    return (days / 30 == 1 ? trKey("{n} month ago") : trKey("{n} months ago"), days / 30)
}

/// MyAnimeList's code out of what was pasted: the page's address, or the code alone (`extractMalCode`).
public func malCode(_ pasted: String) -> String {
    let text = pasted.trimmed
    if let m = text.firstMatch(of: /[?&#]code=([^&\s#]+)/) { return (String(m.1).removingPercentEncoding ?? String(m.1)).trimmed }
    return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\"'")))
}
