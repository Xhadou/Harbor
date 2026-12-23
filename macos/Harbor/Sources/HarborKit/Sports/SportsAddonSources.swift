import Foundation

/// Finding an event in the viewer's own addons (addon-sources-model.ts, addon-sources.ts). Works on the
/// addons as they are stored, `{transportUrl, manifest}`, since the catalogs' options matter here.
public enum SportsAddons {
    public struct Request: Hashable, Sendable {
        var addon: JSON
        var catalog: JSON
        var extras: [Extra]
        struct Extra: Hashable, Sendable { var name: String, value: String }
    }
    public struct Listing: Hashable, Sendable, Identifiable {
        public enum Match: String, Sendable { case event, channel }
        public var id: String
        public var addon: JSON
        public var meta: JSON
        public var match: Match?
        public var name: String { meta["name"]?.string ?? "" }
        public var poster: String? { meta["poster"]?.string?.nilIfEmpty }
        public var addonName: String { addon["manifest"]?["name"]?.string ?? "" }
    }

    private static let sports = JSRegex(#"sport|iptv|live\s*tv|football|soccer|basketball|baseball|cricket|hockey|rugby|tennis|boxing|combat|ufc|mma|wrestling|motorsport|racing|esports"#, "i")
    private static let liveType = JSRegex("^(tv|channel|sports?|events?|live)$", "i"), all = JSRegex("^(all|sports?)$", "i")
    private static let kinds: [(String, JSRegex)] = [
        ("football", #"american.?football|\bnfl\b"#), ("soccer", "football|soccer"), ("basketball", #"basketball|\bnba\b"#), ("baseball", #"baseball|\bmlb\b"#), ("hockey", "hockey"),
        ("combat", "fight|boxing|ufc|mma|combat"), ("motorsport", "motor.?sport|racing|formula"), ("tennis", "tennis"), ("rugby", "rugby"), ("golf", "golf"), ("cricket", "cricket"),
        ("aussie", #"\bafl\b|australian"#), ("esports", "esport"), ("darts", "darts"), ("snooker", "snooker|billiard"),
    ].map { ($0, JSRegex($1, "i")) }
    private static func kind(_ name: String) -> String? { kinds.first { $0.1.test(name) }?.0 }
    private static func s(_ j: JSON?) -> String { j?.string ?? "" }

    /// `sportsAddonCatalogs`
    static func catalogs(_ addon: JSON) -> [JSON] {
        let m = addon["manifest"], hints = m?["behaviorHints"]
        if JS.truthy(hints?["adult"]) || JS.truthy(hints?["configurationRequired"]) { return [] }
        let own = sports.test("\(s(m?["id"])) \(s(m?["name"]))")
        return (m?["catalogs"]?.array ?? []).filter { c in
            !s(c["id"]).isEmpty && !s(c["type"]).isEmpty && s(c["type"]) != "addon_catalog" && (liveType.test(s(c["type"])) || own || sports.test("\(s(c["id"])) \(s(c["name"]))"))
        }
    }

    private static func takes(_ c: JSON, _ extra: String) -> Bool {
        c["extra"]?.array?.contains { s($0["name"]) == extra } == true || c["extraSupported"]?.array?.contains { $0.string == extra } == true
    }

    /// `sportsAddonRequests`: a turn each, so that an addon with many catalogs doesn't hide another.
    static func requests(_ addons: [JSON], _ g: SportsGame, sport: String?) -> [Request] {
        let group = sport == "boxing" ? "combat" : sport?.nilIfEmpty
        let lists = addons.map { a in (a, catalogs(a).filter { c in group == nil || kind(s(c["name"])) == nil || kind(s(c["name"])) == group }) }
        var out: [Request] = []
        for pass in 0..<(lists.map(\.1.count).max() ?? 0) where out.count < 32 {
            next: for (addon, catalogs) in lists where pass < catalogs.count {
                let c = catalogs[pass]
                var extras: [Request.Extra] = []
                for e in c["extra"]?.array ?? [] where JS.truthy(e["isRequired"]) && s(e["name"]) != "search" {
                    let options = (e["options"]?.array ?? []).compactMap(\.string)
                    guard let pick = (group == nil ? nil : options.first { kind($0) == group }) ?? options.first(where: all.test) ?? options.first, !pick.isEmpty else { continue next }
                    extras.append(.init(name: s(e["name"]), value: pick))
                }
                guard takes(c, "search") else { if out.count < 32 { out.append(Request(addon: addon, catalog: c, extras: extras)) }; continue }
                var seen = Set<String>()
                var words = [g.home.name, g.away.name].filter { !$0.isEmpty && seen.insert($0).inserted }
                if words.isEmpty, let name = g.context?.name.nilIfEmpty { words = [name] }
                for w in words where out.count < 32 { out.append(Request(addon: addon, catalog: c, extras: extras + [.init(name: "search", value: w)])) }
            }
        }
        return out
    }

    /// `sportsAddonCatalogUrl`
    static func address(_ r: Request, skip: Int = 0) -> String {
        let values = r.extras + (skip > 0 ? [.init(name: "skip", value: String(skip))] : [])
        let e = JS.encodeURIComponent
        let suffix = values.isEmpty ? "" : "/" + values.map { "\(e($0.name))=\(e($0.value))" }.joined(separator: "&")
        return resource(s(r.addon["transportUrl"]), "catalog/\(e(s(r.catalog["type"])))/\(e(s(r.catalog["id"])))\(suffix).json")
    }

    private static let manifest = JSRegex(#"/manifest\.json/?$"#, "i")
    /// The addon's address with the path put before its query, where configurations sit.
    static func resource(_ transport: String, _ path: String) -> String {
        let parts = JS.split(transport, "#")[0].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        var base = manifest.replacingAll(in: parts[0], with: "")
        while base.hasSuffix("/") { base.removeLast() }
        return "\(base)/\(path)" + (parts.count > 1 && !parts[1].isEmpty ? "?\(parts[1])" : "")
    }

    private static let notWord = JSRegex(#"[^\p{L}\p{N}]+"#, "gu"), marks = JSRegex(#"\p{M}"#, "gu")
    private static func plain(_ t: String) -> String { JS.trim(notWord.replacingAll(in: JS.lowercased(marks.replacingAll(in: JS.normalizedNFKD(t), with: "")), with: " ")) }

    /// `sportsAddonListings`
    static func listings(_ addon: JSON, _ catalog: JSON, _ raw: [JSON], _ g: SportsGame) -> [Listing] {
        let match = EventMatch(g), networks = Set((g.broadcasts ?? []).map(ChannelNames.shared.normal).filter { $0.length >= 3 })
        let codes = [g.home.abbr, g.away.abbr].map(plain), title = plain(g.context?.name ?? "")
        return raw.prefix(1500).compactMap { v in
            guard var o = v.object, let id = v["id"]?.string, let name = v["name"]?.string, !JS.truthy(v["adult"]), !JS.truthy(v["isCollection"]) else { return nil }
            let type = v["type"]?.string ?? s(catalog["type"])
            o["type"] = .string(type)
            let found = match.evidence(name), text = " \(plain(name)) "
            let released = v["releaseDate"]?.string?.nilIfEmpty.flatMap { JS.parseDate($0, timeZone: .current) }
            let otherDay = released.map { abs($0 - Double(g.startMs)) > 36 * 3_600_000 } ?? false
            let bothCodes = codes[0] != codes[1] && codes.allSatisfy { $0.length >= 3 && text.contains(" \($0) ") }
            let named = g.away.name.isEmpty && title.length >= 12 && JS.split(title, " ").count >= 3 && text.contains(" \(title) ")
            let isEvent = !found.conflict && !otherDay && (found.both || found.numberMatch || bothCodes || named)
            return Listing(id: JSON.array([.string(s(addon["transportUrl"])), .string(type), .string(id)]).serialized, addon: addon, meta: .object(o),
                           match: isEvent ? .event : !found.conflict && networks.contains(ChannelNames.shared.normal(name)) ? .channel : nil)
        }
    }

    /// `mergeSportsAddonListings`
    static func merge(_ rows: [Listing]) -> [Listing] {
        var order: [String] = [], by: [String: Listing] = [:]
        for r in rows {
            if by[r.id] == nil { order.append(r.id); by[r.id] = r } else if r.match == .event { by[r.id] = r }
        }
        func rank(_ m: Listing.Match?) -> Int { m == .event ? 0 : m == nil ? 2 : 1 }
        return order.map { by[$0]! }.stableSorted { rank($0.match) < rank($1.match) }
    }
}

/// Asks the addons' catalogs for one event.
public actor SportsAddonSearch {
    public struct Found: Sendable { public var rows: [SportsAddons.Listing] = []; public var failed = 0; public var done = false; public init() {} }
    let http: SportsHTTP
    private var pages: [String: (at: Int, rows: [JSON])] = [:], manifests: [String: (at: Int, manifest: JSON)] = [:]
    public init(_ http: SportsHTTP = SportsHTTP()) { self.http = http }

    /// Older installed copies don't name their catalogs' options: those with sports in them are asked again.
    private func current(_ addons: [JSON]) async -> [JSON] {
        var out = addons
        await withTaskGroup(of: (Int, JSON?).self) { group in
            for (i, a) in addons.enumerated() where !SportsAddons.catalogs(a).isEmpty {
                guard let url = a["transportUrl"]?.string else { continue }
                if let hit = manifests[url], nowMs() - hit.at < 300_000 { out[i] = Self.with(a, hit.manifest); continue }
                group.addTask { [http] in (i, await http.jsonOrNil(url, seconds: 12)) }
            }
            for await (i, m) in group {
                guard let m, m["id"]?.string != nil, m["catalogs"]?.array != nil, let url = addons[i]["transportUrl"]?.string else { continue }
                manifests[url] = (nowMs(), m)
                out[i] = Self.with(addons[i], m)
            }
        }
        return out
    }
    private static func with(_ a: JSON, _ m: JSON) -> JSON { var o = a.object ?? .init(); o["manifest"] = m; return .object(o) }

    private func page(_ url: String) async -> [JSON]? {
        if let hit = pages[url], nowMs() - hit.at < 45_000 { return hit.rows }
        guard let rows = await http.jsonOrNil(url, seconds: 8)?["metas"]?.array else { return nil }
        pages[url] = (nowMs(), Array(rows.prefix(1500)))
        if pages.count > 96, let old = pages.min(by: { $0.value.at < $1.value.at })?.key { pages[old] = nil }
        return pages[url]?.rows
    }

    private func ask(_ r: SportsAddons.Request, _ g: SportsGame) async -> [SportsAddons.Listing]? {
        let pages = r.catalog["extra"]?.array?.contains { $0["name"]?.string == "skip" } == true || r.catalog["extraSupported"]?.array?.contains { $0.string == "skip" } == true ? 3 : 1
        var out: [SportsAddons.Listing] = [], seen = Set<String>(), skip = 0
        for _ in 0..<pages {
            guard !Task.isCancelled else { break }
            guard let raw = await page(SportsAddons.address(r, skip: skip)) else { return out.isEmpty ? nil : out }
            let found = SportsAddons.listings(r.addon, r.catalog, raw, g), new = found.filter { seen.insert($0.id).inserted }
            out += found
            if raw.isEmpty || new.isEmpty || found.contains(where: { $0.match == .event }) { break }
            skip += raw.count
        }
        return out
    }

    public nonisolated func find(_ addons: [JSON], _ g: SportsGame, sport: String?) -> AsyncStream<Found> {
        AsyncStream { stream in
            let task = Task {
                let requests = SportsAddons.requests(await current(addons), g, sport: sport)
                var found = Found(), rows: [SportsAddons.Listing] = []
                await withTaskGroup(of: [SportsAddons.Listing]?.self) { group in
                    var next = 0
                    func start() { if next < requests.count { let r = requests[next]; next += 1; group.addTask { await self.ask(r, g) } } }
                    for _ in 0..<4 { start() }
                    while let some = await group.next() {
                        if let some { rows += some } else { found.failed += 1 }
                        found.rows = SportsAddons.merge(rows)
                        stream.yield(found)
                        start()
                    }
                }
                found.done = true
                stream.yield(found)
                stream.finish()
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }
}

extension SportsAddons {
    /// What a listing plays, with the addon it is from. `failed`: some addon didn't answer.
    public struct Streams: Sendable, Hashable { public var streams: [AddonStream] = []; public var failed = false }

    static func label(_ raw: [JSON], _ addon: JSON) -> [AddonStream] {
        raw.enumerated().compactMap { i, r in
            guard r.object != nil else { return nil }
            var s = AddonStream(json: r)
            s.addonId = addon["manifest"]?["id"]?.string ?? ""; s.addonName = addon["manifest"]?["name"]?.string ?? ""
            s.addonUrl = addon["transportUrl"]?.string; s.addonReturnIdx = Double(i)
            return s
        }
    }
    static func defaultVideo(_ meta: JSON) -> String? { meta["behaviorHints"]?["defaultVideoId"]?.string?.nilIfEmpty }
    /// The streams a listing already carries.
    static func inline(_ meta: JSON) -> [JSON] {
        let videos = meta["videos"]?.array ?? [], id = defaultVideo(meta) ?? meta["id"]?.string
        return (videos.first { $0["id"]?.string == id } ?? (videos.dropFirst().isEmpty ? videos.first : JSON?.none))?["streams"]?.array ?? []
    }
    static func serves(_ addon: JSON, _ resource: String, _ type: String, _ id: String) -> Bool {
        addon.object.flatMap(Stremio.addonOf)?.serves(resource, type: type, id: id) ?? false
    }
}

extension SportsAddonSearch {
    /// `loadSportsAddonStreams`: the listing's own streams, else what its addon and the others have for it.
    public nonisolated func streams(_ l: SportsAddons.Listing, installed: [JSON]) async -> SportsAddons.Streams {
        let type = l.meta["type"]?.string ?? "tv", id = l.meta["id"]?.string ?? ""
        var meta = l.meta
        func inline() -> SportsAddons.Streams? { let s = SportsAddons.label(SportsAddons.inline(meta), l.addon); return s.isEmpty ? nil : .init(streams: s) }
        if let own = inline() { return own }
        let first = SportsAddons.defaultVideo(meta) ?? id
        let found = await ask(l.addon, installed, type, first)
        if !found.streams.isEmpty || Task.isCancelled || !SportsAddons.serves(l.addon, "meta", type, id) { return found }
        let e = JS.encodeURIComponent, url = SportsAddons.resource(l.addon["transportUrl"]?.string ?? "", "meta/\(e(type))/\(e(id)).json")
        guard let more = await http.jsonOrNil(url, seconds: 12)?["meta"]?.object else { return found }
        var o = meta.object ?? .init()
        for (k, v) in more { o[k] = v }
        meta = .object(o)
        if let own = inline() { return own }
        let videos = meta["videos"]?.array ?? []
        guard let video = SportsAddons.defaultVideo(meta) ?? (videos.count == 1 ? videos[0]["id"]?.string : nil), video != first else { return found }
        return await ask(l.addon, installed, type, video)
    }

    /// Three addons at a time, none for longer than 24 seconds in all.
    private nonisolated func ask(_ own: JSON, _ installed: [JSON], _ type: String, _ id: String) async -> SportsAddons.Streams {
        let mine = own["transportUrl"]?.string
        let targets = [own] + installed.filter { $0["transportUrl"]?.string != mine && SportsAddons.serves($0, "stream", type, id) }
        let e = JS.encodeURIComponent, end = nowMs() + 24_000
        return await withTaskGroup(of: (Int, [AddonStream]?).self) { [http] group in
            var next = 0, got: [Int: [AddonStream]] = [:], failed = false
            func start() {
                guard next < targets.count, nowMs() < end else { return }
                let i = next, a = targets[i]
                next += 1
                group.addTask {
                    let url = SportsAddons.resource(a["transportUrl"]?.string ?? "", "stream/\(e(type))/\(e(id)).json")
                    return (i, await http.jsonOrNil(url, seconds: 8).map { SportsAddons.label($0["streams"]?.array ?? [], a) })
                }
            }
            for _ in 0..<3 { start() }
            while let (i, list) = await group.next() {
                if let list { got[i] = list } else { failed = true }
                start()
            }
            return .init(streams: got.keys.sorted().flatMap { got[$0]! }, failed: failed)
        }
    }
}
