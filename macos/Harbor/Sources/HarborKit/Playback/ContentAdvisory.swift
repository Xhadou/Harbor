import Foundation

/// What a film holds that some would rather know first (content-advisory-toast.tsx), as Common Sense
/// Media's review of it says (csm-parser.ts).
public struct ContentAdvisory: Hashable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        case none, mild, moderate, severe
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        /// The review's points, none to five.
        init(points: Double?) { self = points.map { $0 <= 0 ? .none : $0 <= 2 ? .mild : $0 == 3 ? .moderate : .severe } ?? .none }
        public var label: String { [trKey("None"), trKey("Mild"), trKey("Moderate"), trKey("Severe")][rawValue] }
    }
    public enum Kind: String, CaseIterable, Sendable { case violence, sex, profanity, substances }
    public struct Item: Hashable, Sendable {
        public let kind: Kind
        public let severity: Severity
        public init(_ kind: Kind, _ severity: Severity) { self.kind = kind; self.severity = severity }
    }

    public var items: [Item]
    /// "13+", or the film's own rating where there is no age.
    public var badge: String?

    public init(items: [Item], badge: String?) { self.items = items; self.badge = badge }

    /// What the card lists, the worst first.
    public var shown: [Item] { items.filter { $0.severity > .none }.stableSorted { $0.severity > $1.severity } }
    public var isEmpty: Bool { shown.isEmpty && badge == nil }

    // MARK: The review's page

    /// Where a title's review may be, the likeliest first.
    public static func slugs(_ title: String, year: String?) -> [String] {
        let year = year.map { String($0.trimmed.prefix(4)) }.flatMap(\.nilIfBlank)
        let base = slug(title)
        guard !base.isEmpty else { return [] }
        var out = [base]
        if base.contains("and") {
            let without = tidy(base.replacing("and", with: "").replacing(/--+/, with: "-"))
            if !without.isEmpty { out.append(without) }
        }
        if let year { out += ["\(base)-\(year)", "\(base)-\(year)-movie", "\(base)-movie", "\(base)-tv"] }
        if base.hasPrefix("the-") {
            let without = String(base.dropFirst(4))
            out.append(without)
            if let year { out.append("\(without)-\(year)") }
        }
        if let cut = title.firstRange(of: /:|\s+-\s+/) {
            let main = slug(String(title[..<cut.lowerBound]).trimmed)
            if !main.isEmpty, main != base {
                out.append(main)
                if let year { out.append("\(main)-\(year)") }
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    private static func slug(_ s: String) -> String {
        let plain = String(String.UnicodeScalarView(s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
        return tidy(plain.replacing(/['’:]/, with: "").replacing("&", with: "and").replacing(/[^a-z0-9]+/, with: "-"))
    }

    private static func tidy(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "-")) }

    /// nil when the page says nothing of the kind.
    public static func parse(_ html: String) -> ContentAdvisory? {
        guard html.utf16.count >= 50 else { return nil }
        func first(_ pattern: Regex<(Substring, Substring)>) -> String? { html.firstMatch(of: pattern.ignoresCase()).map { String($0.output.1) } }
        var age: Double?, rating: String?, points: [Kind: Double] = [:]

        let block = first(/"amplitude_props":\s*({[\s\S]*?"csm_user_member_type":"[^"]*"})/)
            ?? first(/"amplitude_props":\s*({[\s\S]*?"csm_content_type":"[^"]*"[\s\S]*?})/)
            ?? first(/"amplitude_props":\s*({[\s\S]*?})/)
        if let block, let o = try? JSON(parsing: block).object {
            func number(_ k: String) -> Double? { o[k].flatMap { $0.double ?? $0.string.flatMap(Double.init) } }
            age = number("csm_review_rating_age")
            rating = o.content("csm_title_industry_rating_mpaa") ?? o.content("csm_title_industry_rating_tv")
            points[.violence] = number("csm_review_rating_details_violence")
            points[.sex] = number("csm_review_rating_details_sex")
            points[.profanity] = number("csm_review_rating_details_language")
            points[.substances] = number("csm_review_rating_details_drugs")
        }
        if points[.violence] == nil || age == nil {
            for part in first(/"csm_content_grid":\s*"([^"]+)"/)?.split(separator: ",") ?? [] {
                let pair = part.split(separator: ":", omittingEmptySubsequences: false).map { String($0).trimmed }
                guard pair.count > 1, let score = pair[1].isEmpty ? 0 : Double(pair[1]) else { continue }
                for (word, kind) in [("violen", Kind.violence), ("sex", .sex), ("langua", .profanity), ("drugs", .substances)] where pair[0].hasPrefix(word) && points[kind] == nil {
                    points[kind] = score
                }
            }
            if age == nil { age = first(/"csm_age_rating":\s*"(\d+)"/).flatMap(Double.init) }
            if rating == nil, let r = first(/"csm_outside_rating":\s*"([^"]+)"/), r != "NR" { rating = r }
        }
        if age == nil { age = first(/class=["']rating__age["'][^>]*>\s*age\s*(\d+)\+?/).flatMap(Double.init) }
        let badge = age.flatMap { $0 > 0 ? "\(Int($0))+" : nil } ?? (rating == "NR" ? nil : rating)
        guard !points.isEmpty || badge != nil else { return nil }
        return ContentAdvisory(items: Kind.allCases.map { Item($0, Severity(points: points[$0])) }, badge: badge)
    }
}

/// Finds a title's advisory, once a session.
public actor Advisories {
    private let http: HTTPClient
    private var known: [String: ContentAdvisory?] = [:]

    /// The site turns away what doesn't call itself a browser.
    private static let headers = [
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36",
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language": "en-US,en;q=0.9",
    ]

    public init(http: HTTPClient) { self.http = http }

    public func of(imdb: String) async -> ContentAdvisory? {
        guard let id = imdb.firstMatch(of: /tt\d+/).map({ String($0.output) }) else { return nil }
        if let known = known[id] { return known }
        let found = await look(id)
        if !Task.isCancelled { known[id] = .some(found) }
        return found
    }

    /// Its English name comes from Cinemeta: the one on screen may be in another language.
    private func look(_ id: String) async -> ContentAdvisory? {
        let client = AddonClient(http: http)
        for type in ["series", "movie"] {
            guard let meta = try? await client.meta(at: Stremio.cinemeta, type: type, id: id), !meta.name.isEmpty else { continue }
            let kinds = type == "movie" ? ["movie-reviews", "tv-reviews"] : ["tv-reviews", "movie-reviews"]
            for slug in ContentAdvisory.slugs(meta.name, year: meta.releaseInfo) {
                for kind in kinds {
                    guard !Task.isCancelled else { return nil }
                    if let r = try? await http.send(HTTPRequest("GET", "https://www.commonsensemedia.org/\(kind)/\(slug)", headers: Self.headers)), r.ok,
                       let found = ContentAdvisory.parse(r.text) { return found }
                }
            }
            return nil
        }
        return nil
    }
}
