import Foundation

/// How a status addon says the profile's subscriptions stand (lib/streams/aiostatus.ts).
public struct ServiceHealth: Hashable, Sendable, Identifiable {
    public enum Status: String, Sendable { case active, expiring, expired, unknown }
    public var id: String
    public var name: String
    public var status: Status
    public var daysLeft: Int?
    public var quotaUsed: Int?
    /// The addon's own words.
    public var line: String

    /// The settings field of the key this is about: "tbKey".
    public var keyField: String? { Self.fields[(id.hasPrefix("ds:") ? String(id.dropFirst(3)) : id).lowercased()] }

    private static let fields = [
        "premiumize": "pmKey", "realdebrid": "rdKey", "real-debrid": "rdKey", "rd": "rdKey", "torbox": "tbKey", "alldebrid": "adKey", "all-debrid": "adKey", "ad": "adKey",
        "debridlink": "dlKey", "debrid-link": "dlKey", "dl": "dlKey", "pm": "pmKey", "tb": "tbKey",
    ]
    private static let named = [("premiumize", "pm"), (#"real[\s-]?debrid"#, "rd"), ("torbox", "tb"), (#"all[\s-]?debrid"#, "ad"), (#"debrid[\s-]?link"#, "dl")]

    init(id: String, name: String, stream s: JSON.Object) {
        self.id = id; self.name = name
        let head = s.content("name") ?? "", title = s.content("title") ?? "", text = "\(head)\n\(title)\n\(s.content("description") ?? "")"
        func found(_ pattern: String) -> Int? {
            guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let g = Range(m.range(at: 1), in: text) else { return nil }
            return Int(text[g])
        }
        func says(_ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        // A four-digit number is points or the like, not days.
        let days = (found(#"Days?\s+left[:\s]+(-?\d+)"#) ?? found(#"(-?\d{1,4})\s*days?\s+(?:left|remaining)"#)).flatMap { (0...2000).contains($0) ? $0 : nil }
        daysLeft = days
        quotaUsed = found(#"(\d{1,3})\s*%"#)
        status = if says(#"🔴|⛔|✗|❌|\bEXPIRED\b|\bINACTIVE\b|\bSUSPENDED\b|NOT[\s_-]*PREMIUM"#) { .expired }
            else if says(#"🟡|\bEXPIRING\b"#) || days.map({ $0 <= 7 }) == true { .expiring }
            else if says(#"🟢|✅|\bACTIVE\b|\bPREMIUM\b"#) || days != nil { .active } else { .unknown }
        func line(_ t: String) -> String? { t.split(whereSeparator: \.isNewline).map(String.init).first { $0.trimmed.count > 2 } }
        self.line = line(head) ?? line(title) ?? String(text.trimmed.prefix(100))
    }

    public struct Report: Hashable, Sendable { public var addon: String; public var services: [ServiceHealth] }

    /// The first status addon among an account's (their descriptors).
    public static func source(_ addons: [JSON.Object]) -> JSON.Object? {
        addons.first { AddonRanking.isStatusOnly(AddonDescriptor(manifestId: $0.object("manifest")?.string("id"), manifestName: $0.object("manifest")?.string("name"), resourceNames: [], transportUrl: $0.string("transportUrl") ?? "")) }
    }

    public static func report(_ addons: [JSON.Object], http: HTTPClient) async -> Report? {
        guard let a = source(addons),
              let url = a.string("transportUrl"), let base = url.range(of: "/manifest.json").map({ String(url[..<$0.lowerBound]) }) else { return nil }
        let tail = url.range(of: "/manifest.json").map { String(url[$0.upperBound...]) } ?? ""
        @Sendable func ask(_ path: String) async -> JSON.Object? { (try? await http.send(HTTPRequest("GET", "\(base)/\(path).json\(tail)"))).flatMap { $0.ok ? $0.json?.object : nil } }
        let listed = (a.object("manifest")?.array("catalogs") ?? []).compactMap(\.object)
        let lists: [(type: String, id: String)] = listed.isEmpty ? [("other", "debridstatus_catalog")]
            : listed.filter { !($0.array("extra") ?? []).contains { $0["isRequired"]?.bool == true } }.compactMap { c in c.string("type").flatMap { t in c.string("id").map { (t, $0) } } }
        var seen: Set<String> = [], all: [(id: String, name: String?, type: String)] = []
        for l in lists {
            for m in await ask("catalog/\(l.type.queryEncoded)/\(l.id.queryEncoded)")?.array("metas") ?? [] {
                if let o = m.object, let id = o.content("id"), seen.insert(id).inserted { all.append((id, o.content("name")?.trimmed, l.type)) }
            }
        }
        var out = await withTaskGroup(of: ServiceHealth?.self) { group in
            for m in all {
                group.addTask {
                    guard let s = await ask("stream/\(m.type.queryEncoded)/\(m.id.queryEncoded)")?.array("streams")?.first?.object else { return nil }
                    return ServiceHealth(id: m.id, name: m.name.flatMap { $0.isEmpty ? nil : $0 } ?? m.id.replacing(/^[A-Za-z]+:/, with: ""), stream: s)
                }
            }
            return await group.reduce(into: [ServiceHealth]()) { if let h = $1 { $0.append(h) } }
        }
        // Some only answer for a film or an episode, one source a service.
        if !out.contains(where: { $0.keyField != nil }) {
            for probe in ["movie/tt0111161", "series/tt0944947"] {
                for s in (await ask("stream/\(probe)")?.array("streams") ?? []).compactMap(\.object) {
                    let text = ["name", "title", "description"].compactMap { s.content($0) }.joined(separator: "\n")
                    guard let slug = named.first(where: { text.range(of: "\\b\($0.0)\\b", options: [.regularExpression, .caseInsensitive]) != nil })?.1, !out.contains(where: { $0.id == "ds:\(slug)" }) else { continue }
                    out.append(ServiceHealth(id: "ds:\(slug)", name: slug.uppercased(), stream: s))
                }
                if out.contains(where: { $0.keyField != nil }) { break }
            }
        }
        return Report(addon: a.object("manifest")?.content("name") ?? "AIOStatus", services: out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }
}
