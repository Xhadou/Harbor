import Foundation

// Letterboxd. Its lists come from the Stremboxd addon, where the profile has installed an address it got at stremboxd.com:
// their developer allows that and nothing else, so Loaf signs nobody in there, makes no address of its own and asks their
// server only what any addon is asked. Reviews are read from letterboxd.com itself.

/// The `letterboxd` part of the settings, as far as it still says something. The rest stays as it was.
public struct LetterboxdChoice: Hashable, Sendable {
    private var o: JSON.Object

    public init(_ settings: JSON.Object?) { o = settings?.object("letterboxd") ?? JSON.Object() }

    /// It was used before there was an address to paste.
    public var enabled: Bool {
        get { o.bool("enabled") ?? false }
        set { o["enabled"] = .bool(newValue) }
    }
    /// The member whose friends' reviews can be read, where one was named before.
    public var username: String { get { o.content("username")?.trimmed ?? "" } set { o["username"] = .string(newValue.trimmed) } }
    public var stored: JSON { .object(o) }
}

public struct LetterboxdReview: Hashable, Sendable, Identifiable {
    public var text: String
    public var author: String
    public var authorPage: String?
    public var avatar: String?
    /// "★★★½"
    public var stars: String?
    public var language: String?
    public var date: Int?
    public var page: String
    var rest: String?
    public var id: String { author + "\u{0}" + text.prefix(80) }

    /// "★★★½" → 3.5
    public var score: Double? {
        guard let stars else { return nil }
        let n = Double(stars.count { $0 == "★" }) + (stars.contains("½") ? 0.5 : 0)
        return n > 0 ? n : nil
    }
}

public struct LetterboxdReviews: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Sendable {
        case popular, newest, highest, lowest, longest
        var path: String {
            switch self { case .popular, .longest: "by/activity/"; case .newest: "by/added/"; case .highest: "by/entry-rating/"; case .lowest: "by/entry-rating-lowest/" }
        }
    }
    public var list: [LetterboxdReview] = []
    /// A later page was refused, and the film's own page filled in.
    public var partial = false
    /// The order asked for couldn't be had: the film's page has no dates.
    public var unsorted = false
}

public actor Letterboxd {
    /// The sign-in of earlier versions, which nothing uses any more.
    public static let key = "harbor.letterboxd.session.v1"
    /// What their addon calls itself, whatever it was set to show.
    public static let addon = "community.stremboxd"

    private let trackers: Trackers
    private let http: HTTPClient
    private var slugs: [String: String] = [:]

    public init(trackers: Trackers, http: HTTPClient) { self.trackers = trackers; self.http = http }

    /// The list of the addon that is the member's watchlist.
    public static func watchlist(of a: Addon) -> Catalog? { a.catalogs.first { $0.browsable && $0.id.lowercased().contains("watchlist") } }

    /// Its films as My Library shows them, each once.
    public static func saved(_ films: [Meta]) -> [LibraryEntry] {
        var seen = Set<String>()
        return films.filter { seen.insert($0.id).inserted }.map { TrackedTitle(meta: $0).saved }
    }

    // MARK: The old sign-in

    /// The name in the sign-in this profile itself still has; empty where it can't be read, nil without one.
    public func old(_ profile: String) async -> String? {
        await trackers.kept(profile, Self.key).map { (try? JSON(parsing: $0))?.object?.content("username") ?? "" }
    }

    public func forgetOld(_ profile: String) async { await trackers.keep(profile, Self.key, nil) }

    // MARK: Reviews

    /// A film's own page on letterboxd.com, by its IMDb number.
    public nonisolated static func page(imdb: String) -> String { "https://letterboxd.com/imdb/\(imdb)/" }

    /// A page of letterboxd.com; nil when it is refused or asks whether this is a person.
    private func html(_ url: String) async -> String? {
        let headers = ["Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language": "en-US,en;q=0.9"]
        guard let r = try? await http.send(HTTPRequest("GET", url, headers: headers)), r.ok else { return nil }
        let text = r.text
        return text.contains("Just a moment...") || text.contains("__cf_chl_opt") ? nil : text
    }

    private func slug(_ imdb: String, _ film: String?) async -> String? {
        if let s = slugs[imdb] { return s }
        guard let film, let m = film.firstMatch(of: /letterboxd\.com\/film\/([^\/"'?\s#]+)/) else { return nil }
        slugs[imdb] = String(m.1)
        return slugs[imdb]
    }

    /// A film's reviews: the first pages in the order asked for, one after another. Where those are refused, what stands on the film's own page.
    public func reviews(imdb: String, _ sort: LetterboxdReviews.Sort) async -> LetterboxdReviews {
        var film = slugs[imdb] == nil ? await html(Self.page(imdb: imdb)) : nil
        if slugs[imdb] == nil, film == nil { return LetterboxdReviews() }
        let slug = await slug(imdb, film), base = slug.map { "https://letterboxd.com/film/\($0)/reviews/" } ?? Self.page(imdb: imdb)
        var out: [LetterboxdReview] = [], refused = slug == nil
        if slug != nil {
            for n in 1...3 {
                guard let page = await html(base + sort.path + (n > 1 ? "page/\(n)/" : "")) else { refused = true; break }
                let found = Self.reviews(in: page, page: base)
                if found.isEmpty { break }
                out += found
            }
        }
        let some = !out.isEmpty
        if refused {
            if film == nil { film = await html(Self.page(imdb: imdb)) }
            let seen = Set(out.map(\.id))
            out += film.map { Self.reviews(in: $0, page: base).filter { !seen.contains($0.id) } } ?? []
        }
        out = await whole(out)
        switch sort {
        case .longest: out = out.stableSorted(by: { $0.text.count > $1.text.count })
        // One without stars goes last either way.
        case .highest where refused: out = out.stableSorted(by: { $0.score ?? -1 > $1.score ?? -1 })
        case .lowest where refused: out = out.stableSorted(by: { $0.score ?? 6 < $1.score ?? 6 })
        default: break
        }
        return LetterboxdReviews(list: out, partial: some && refused, unsorted: sort == .newest && refused && !out.isEmpty)
    }

    /// What the people a member follows wrote.
    public func friendsReviews(username: String, imdb: String) async -> [LetterboxdReview] {
        guard username.wholeMatch(of: /[A-Za-z0-9_]+/) != nil, let slug = slugs[imdb] == nil ? await slug(imdb, await html(Self.page(imdb: imdb))) : slugs[imdb] else { return [] }
        let url = "https://letterboxd.com/\(username)/friends/film/\(slug)/reviews/"
        return await html(url).map { Self.reviews(in: $0, page: url) } ?? []
    }

    /// Lists cut a long review short; the rest stands on a page of its own.
    private func whole(_ list: [LetterboxdReview]) async -> [LetterboxdReview] {
        var out = list
        let cut = list.indices.filter { list[$0].text.hasSuffix("…") || list[$0].text.hasSuffix("...") }.filter { list[$0].rest?.wholeMatch(of: /\/s\/full-text\/[\w:-]+\/?/) != nil }
        for start in stride(from: 0, to: cut.count, by: 3) {
            await withTaskGroup(of: (Int, String?).self) { group in
                for i in cut[start..<min(start + 3, cut.count)] {
                    let path = list[i].rest!
                    group.addTask { [self] in (i, await html("https://letterboxd.com" + path).flatMap(Self.fullText)) }
                }
                for await (i, text) in group { if let text { out[i].text = text } }
            }
        }
        return out
    }

    static func reviews(in html: String, page: String) -> [LetterboxdReview] {
        html.matches(of: /<article\b[^>]*class="[^"]*\bproduction-viewing\b[^"]*"[^>]*>(.*?)<\/article>/.dotMatchesNewlines()).compactMap { match in
            let a = String(match.1)
            guard let open = a.firstMatch(of: /<(\w+)\b[^>]*class="[^"]*\bjs-review-body\b[^"]*"[^>]*>/) else { return nil }
            let tag = String(open.0), text = Markup.text(Markup.inside(a, from: open.range.upperBound, tag: String(open.1)))
            guard !text.isEmpty else { return nil }
            func whole(_ p: String) -> String { p.hasPrefix("http") ? p : "https://letterboxd.com\(p)" }
            let avatar = a.firstMatch(of: /<a\b[^>]*class="[^"]*\bavatar\b[^"]*"[^>]*>(.*?)<\/a>/.dotMatchesNewlines())
            let stars = a.firstMatch(of: /class="[^"]*\binline-rating\b[^"]*"[^>]*>.*?<svg\b[^>]*>/.dotMatchesNewlines()).flatMap { m in
                String(m.0).matches(of: /<svg\b[^>]*>/).last.flatMap { Markup.attribute("aria-label", of: String($0.0)) }
            }
            let name = a.firstMatch(of: /<(\w+)\b[^>]*class="[^"]*\bdisplayname\b[^"]*"[^>]*>/).map { Markup.text(Markup.inside(a, from: $0.range.upperBound, tag: String($0.1))) }
            let day = a.firstMatch(of: /<time\b[^>]*>/).flatMap { Markup.attribute("datetime", of: String($0.0)) }
            return LetterboxdReview(
                text: text, author: name ?? "", authorPage: avatar.flatMap { Markup.attribute("href", of: String($0.0.prefix { $0 != ">" }) + ">") }.map(whole),
                avatar: avatar.flatMap { String($0.1).firstMatch(of: /<img\b[^>]*>/) }.flatMap { Markup.attribute("src", of: String($0.0)) }.map(whole),
                stars: stars, language: Markup.attribute("lang", of: tag), date: day.flatMap { PublicMetaDb.date($0) ?? ISODate.dateMs($0) }, page: page, rest: Markup.attribute("data-full-text-url", of: tag))
        }
    }

    static func fullText(_ html: String) -> String? {
        var h = html
        if let open = html.firstMatch(of: /<(\w+)\b[^>]*class="[^"]*\b(?:js-review-body|body-text)\b[^"]*"[^>]*>/) { h = Markup.inside(html, from: open.range.upperBound, tag: String(open.1)) } else if html.contains("<html") || html.contains("<div") { return nil }
        return Markup.text(h).nilIfBlank
    }
}

/// The little of HTML that a page's text needs.
enum Markup {
    static func attribute(_ name: String, of tag: String) -> String? {
        guard let r = tag.range(of: " \(name)=\"") else { return nil }
        return decoded(String(tag[r.upperBound...].prefix { $0 != "\"" })).nilIfBlank
    }

    /// What stands between an opened tag and its own end.
    static func inside(_ html: String, from: String.Index, tag: String) -> String {
        var depth = 1, at = from
        while let r = html.range(of: "<", range: at..<html.endIndex) {
            let rest = html[r.upperBound...]
            if rest.hasPrefix("/\(tag)>") {
                depth -= 1
                if depth == 0 { return String(html[from..<r.lowerBound]) }
            } else if rest.hasPrefix("\(tag)>") || rest.hasPrefix("\(tag) ") { depth += 1 }
            at = r.upperBound
        }
        return String(html[from...])
    }

    /// Words alone, a blank line between paragraphs.
    static func text(_ html: String) -> String {
        let marked = html.replacing(/\s+/, with: " ").replacing(/<br\s*\/?>/, with: "\n").replacing(/<\/p>\s*/, with: "\n\n").replacing(/<[^>]+>/, with: "")
        return decoded(marked).split(on: "\n").map(\.trimmed).joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n").trimmed
    }

    static func decoded(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{a0}", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "hellip": "…", "mdash": "—", "ndash": "–"]
        return s.replacing(/&(#x?)?([0-9A-Za-z]+);/) { m in
            let v = String(m.2)
            guard let kind = m.1 else { return named[v] ?? String(m.0) }
            return UInt32(v, radix: kind.count == 2 ? 16 : 10).flatMap(Unicode.Scalar.init).map(String.init) ?? String(m.0)
        }
    }
}
