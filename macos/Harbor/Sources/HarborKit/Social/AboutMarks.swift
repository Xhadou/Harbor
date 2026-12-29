import Foundation

/// The buttons over the About text, and what each puts there (about-editor.tsx, embed-prompt.tsx).
public enum AboutMark: String, CaseIterable, Sendable {
    case bold, italic, underline, strike, quote, code, list, link, picture, youtube, spotify

    public var label: String {
        switch self {
        case .bold: trKey("Bold")
        case .italic: trKey("Italic")
        case .underline: trKey("Underline")
        case .strike: trKey("Strikethrough")
        case .quote: trKey("Quote")
        case .code: trKey("Code")
        case .list: trKey("List")
        case .link: trKey("Link")
        case .picture: trKey("Image")
        case .youtube: trKey("YouTube")
        case .spotify: trKey("Spotify")
        }
    }

    var around: (open: String, close: String) {
        switch self {
        case .bold: ("[b]", "[/b]")
        case .italic: ("[i]", "[/i]")
        case .underline: ("[u]", "[/u]")
        case .strike: ("[s]", "[/s]")
        case .quote: ("[quote]", "[/quote]")
        case .code: ("[code]", "[/code]")
        case .list: ("[list]\n[*] ", "\n[/list]")
        case .link: ("[url=https://]", "[/url]")
        case .picture: ("[img]", "[/img]")
        case .youtube: ("[youtube]", "[/youtube]")
        case .spotify: ("[spotify]", "[/spotify]")
        }
    }

    /// Stands between the marks when nothing is selected.
    public var stand: String? {
        switch self {
        case .list: trKey("item")
        case .link: trKey("link text")
        default: nil
        }
    }

    /// Asks for an address first.
    public var asks: Bool { ask != nil }

    public struct Ask: Sendable { public var title, placeholder, hint, bad: String }
    public var ask: Ask? {
        switch self {
        case .youtube: Ask(title: trKey("Embed a YouTube video"), placeholder: "https://youtu.be/...", hint: trKey("Paste any YouTube link. Watch, share, shorts or embed all work."), bad: trKey("That does not look like a YouTube link."))
        case .spotify: Ask(title: trKey("Embed from Spotify"), placeholder: "https://open.spotify.com/...", hint: trKey("Paste a track, album or playlist link."), bad: trKey("That does not look like a Spotify link."))
        case .picture: Ask(title: trKey("Add an image"), placeholder: "https://...", hint: trKey("Paste a direct image link."), bad: trKey("Image links need to start with https."))
        default: nil
        }
    }

    /// The marks for an address, or nil where it isn't one of this kind.
    public func built(_ raw: String) -> String? {
        switch self {
        case .youtube: AboutEmbed.youtubeId(raw).map { "[youtube]https://youtu.be/\($0)[/youtube]" }
        case .spotify: AboutEmbed.spotifyPlace(raw).map { "[spotify]https://open.spotify.com/\($0.type)/\($0.id)[/spotify]" }
        case .picture: raw.trimmed.wholeMatch(of: /(?i)https:\/\/\S+/) == nil ? nil : "[img]\(raw.trimmed)[/img]"
        default: nil
        }
    }

    /// The text with the marks round what is selected, cut to `most`, and where the caret goes.
    public func put(into text: String, _ picked: Range<String.Index>, stand: String, most: Int) -> (text: String, caret: String.Index) {
        let inside = picked.isEmpty ? stand : String(text[picked])
        return Self.splice(text, picked, around.open + inside + around.close, most)
    }

    /// An embed on a line of its own.
    public static func insert(_ built: String, into text: String, at: String.Index, most: Int) -> (text: String, caret: String.Index) {
        let starts = at == text.startIndex || text[text.index(before: at)] == "\n"
        return splice(text, at..<at, (starts ? "" : "\n") + built + "\n", most)
    }

    private static func splice(_ text: String, _ at: Range<String.Index>, _ new: String, _ most: Int) -> (text: String, caret: String.Index) {
        let head = text[..<at.lowerBound] + new
        let whole = String((head + text[at.upperBound...]).prefix(most))
        return (whole, whole.index(whole.startIndex, offsetBy: head.count, limitedBy: whole.endIndex) ?? whole.endIndex)
    }
}

/// What somebody put in their About to be seen or played (bbcode.ts).
public enum AboutEmbed: Hashable, Sendable {
    case picture(String)
    case video(String)
    case youtube(String)
    case spotify(type: String, id: String)
    case title(id: String, kind: String, name: String, poster: String?)

    static let most = 8

    static func read(_ tag: String, _ raw: String) -> AboutEmbed? {
        switch tag {
        case "img": return secure(raw).map(AboutEmbed.picture)
        case "video": return secure(raw).map(AboutEmbed.video)
        case "youtube": return youtubeId(raw).map(AboutEmbed.youtube)
        case "spotify": return spotifyPlace(raw).map { .spotify(type: $0.type, id: $0.id) }
        case "media":
            let p = raw.split(separator: "|", omittingEmptySubsequences: false).map { String($0).trimmed }
            guard p.count > 2, !p[0].isEmpty, !p[2].isEmpty else { return nil }
            let art = p.count > 3 && p[3].wholeMatch(of: /(?i)https:\/\/[^\s<>"']+/) != nil ? p[3] : nil
            return .title(id: p[0], kind: p[1].isEmpty ? "movie" : p[1], name: p[2], poster: art)
        default: return nil
        }
    }

    private static func secure(_ raw: String) -> String? { raw.trimmed.lowercased().hasPrefix("https://") ? MarkedText.link(raw) : nil }

    /// "movie", "series", "anime" and "manga" in words.
    public static func kindLabel(_ kind: String) -> String {
        switch kind {
        case "movie": trKey("Movie")
        case "series": trKey("Series")
        case "anime": trKey("Anime")
        case "manga": trKey("Manga")
        default: trKey("Title")
        }
    }

    static func youtubeId(_ raw: String) -> String? {
        let t = raw.trimmed
        func ok(_ s: Substring?) -> String? { s.flatMap { $0.wholeMatch(of: /[A-Za-z0-9_-]{11}/) == nil ? nil : String($0) } }
        if let id = ok(t[...]) { return id }
        guard let u = URLComponents(string: t), var host = u.host?.lowercased() else { return nil }
        for p in ["www.", "m."] where host.hasPrefix(p) { host.removeFirst(p.count) }
        if host == "youtu.be" { return ok(u.path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).first) }
        guard host == "youtube.com" || host == "youtube-nocookie.com" else { return nil }
        if let v = u.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty { return ok(v[...]) }
        return u.path.firstMatch(of: /\/(?:embed|shorts|v)\/([A-Za-z0-9_-]{11})/).map { String($0.output.1) }
    }

    static func spotifyPlace(_ raw: String) -> (type: String, id: String)? {
        let t = raw.trimmed, types: Set<String> = ["track", "album", "playlist", "artist", "episode", "show"]
        if let m = t.wholeMatch(of: /(?i)spotify:(track|album|playlist|artist|episode|show):([A-Za-z0-9]+)/) { return (m.output.1.lowercased(), String(m.output.2)) }
        guard let u = URLComponents(string: t), let host = u.host?.lowercased(), (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) == "open.spotify.com" else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        guard let i = parts.firstIndex(where: { types.contains($0.lowercased()) }), parts.indices.contains(i + 1), parts[i + 1].wholeMatch(of: /[A-Za-z0-9]+/) != nil else { return nil }
        return (parts[i].lowercased(), parts[i + 1])
    }
}
