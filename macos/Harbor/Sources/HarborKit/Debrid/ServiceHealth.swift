import Foundation

/// How long the viewer's subscriptions still run, as their AIOStatus addon tells it (streams/aiostatus.ts).
public struct ServiceHealth: Hashable, Sendable {
    public enum Status: String, Sendable { case active, expiring, expired, unknown }

    public struct Service: Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var slug: DebridSlug?
        public var status = Status.unknown
        public var daysLeft: Int?
        public var quotaUsedPercent: Int?
        /// The addon's own line about it.
        public var line = ""
    }

    public var addon: String
    public var services: [Service]

    public subscript(slug: DebridSlug) -> Service? { services.first { $0.slug == slug } }
    public var troubled: Int { services.count { $0.status == .expiring || $0.status == .expired } }

    /// Nil without such an addon.
    public static func read(_ addons: [Addon], http: HTTPClient) async -> ServiceHealth? {
        guard let addon = addons.first(where: { AddonRanking.isStatusOnly($0.ranked) }) else { return nil }
        let catalogs = addon.catalogs.isEmpty ? [(type: "other", id: "debridstatus_catalog")] : addon.catalogs.filter(\.browsable).map { (type: $0.type, id: $0.id) }
        var found: [(id: String, name: String?, type: String)] = []
        for c in catalogs {
            guard let body = try? await http.getObject("\(addon.base)/catalog/\(c.type.queryEncoded)/\(c.id.queryEncoded).json") else { continue }
            for m in body["metas"]?.array ?? [] {
                guard let id = m["id"].text, !id.isEmpty, !found.contains(where: { $0.id == id }) else { continue }
                found.append((id, m["name"].text?.trimmed, c.type))
            }
        }
        let asked = found
        var services = await withTaskGroup(of: Service?.self) { group in
            for m in asked {
                group.addTask {
                    guard let body = try? await http.getObject("\(addon.base)/stream/\(m.type.queryEncoded)/\(m.id.queryEncoded).json"),
                          let stream = body["streams"]?.array?.first else { return nil }
                    var s = parse(stream, id: m.id)
                    s.name = m.name.flatMap { $0.isEmpty ? nil : $0 } ?? m.id.replacing(/^[A-Za-z]+:/, with: "")
                    s.slug = slug(id: m.id)
                    return s
                }
            }
            return await group.reduce(into: [Service]()) { if let s = $1 { $0.append(s) } }
        }
        services.sort { $0.name.localizedCompare($1.name) == .orderedAscending }
        if !services.contains(where: { $0.slug != nil }) {
            // Some say it as sources of any title at all.
            for path in ["movie/tt0111161", "series/tt0944947"] {
                let streams = (try? await http.getObject("\(addon.base)/stream/\(path).json"))?["streams"]?.array ?? []
                var any = false
                for stream in streams {
                    guard let slug = named(in: text(stream)), !services.contains(where: { $0.slug == slug }) else { continue }
                    var s = parse(stream, id: "ds:\(slug.rawValue)")
                    s.name = slug.name; s.slug = slug
                    services.append(s)
                    any = true
                }
                if any { break }
            }
        }
        return ServiceHealth(addon: addon.name, services: services)
    }

    private static func text(_ s: JSON) -> String { "\(s["name"].text ?? "")\n\(s["title"].text ?? "")\n\(s["description"].text ?? "")" }

    private static func slug(id: String) -> DebridSlug? {
        switch (id.hasPrefix("ds:") ? String(id.dropFirst(3)) : id).lowercased() {
        case "premiumize": .pm
        case "realdebrid", "real-debrid", "rd": .rd
        case "torbox": .tb
        case "alldebrid", "all-debrid", "ad": .ad
        case "debridlink", "debrid-link", "dl": .dl
        default: nil
        }
    }

    private static func named(in text: String) -> DebridSlug? {
        let t = text.lowercased()
        if t.contains(/\bpremiumize\b/) { return .pm }
        if t.contains(/\breal[\s-]?debrid\b/) { return .rd }
        if t.contains(/\btorbox\b/) { return .tb }
        if t.contains(/\ball[\s-]?debrid\b/) { return .ad }
        if t.contains(/\bdebrid[\s-]?link\b/) { return .dl }
        return nil
    }

    static func parse(_ stream: JSON, id: String) -> Service {
        let text = text(stream)
        var s = Service(id: id, name: id)
        let days = text.firstMatch(of: /(?i)Days?\s+left[:\s]+(-?\d+)/)?.1 ?? text.firstMatch(of: /(?i)(-?\d{1,4})\s*days?\s+(?:left|remaining)/)?.1
        // Years ahead is some other number: Premiumize's points, say.
        s.daysLeft = days.flatMap { Int($0) }.flatMap { (0...2000).contains($0) ? $0 : nil }
        s.quotaUsedPercent = text.firstMatch(of: /(\d{1,3})\s*%/).flatMap { Int($0.1) }
        func has(_ signs: String, _ words: Regex<Substring>) -> Bool { text.unicodeScalars.contains { signs.unicodeScalars.contains($0) } || text.contains(words) }
        if has("🔴⛔✗❌", /(?i)\bEXPIRED\b|\bINACTIVE\b|\bSUSPENDED\b|NOT[\s_-]*PREMIUM/) { s.status = .expired }
        else if has("🟡", /(?i)\bEXPIRING\b/) || s.daysLeft.map({ $0 <= 7 }) == true { s.status = .expiring }
        else if has("🟢✅", /(?i)\bACTIVE\b|\bPREMIUM\b/) || s.daysLeft != nil { s.status = .active }
        s.line = [stream["name"].text, stream["title"].text].lazy.compactMap { $0?.split(whereSeparator: \.isNewline).first { $0.trimmingCharacters(in: .whitespaces).count > 2 } }.first.map(String.init)
            ?? String(text.trimmed.prefix(100))
        return s
    }
}

/// The streaming services a profile has ticked (settings `streaming`).
public enum StreamingServices {
    public static let all = DailyRows.services.map { (key: $0.key, name: $0.name) }
    static let first: Set<String> = ["netflix", "disney", "hulu", "prime", "apple", "max", "paramount", "peacock", "crunchyroll", "amcplus", "starz", "shudder"]

    public static func isOn(_ key: String, _ settings: JSON.Object?) -> Bool { settings?.object("streaming")?[key]?.looseBool ?? first.contains(key) }

    /// The whole of it as it is written, with one service turned over.
    public static func turned(_ key: String, _ settings: JSON.Object?) -> JSON {
        var o = settings?.object("streaming") ?? JSON.Object()
        for s in all where o[s.key] == nil { o[s.key] = .bool(first.contains(s.key)) }
        o[key] = .bool(!isOn(key, settings))
        return .object(o)
    }
}
