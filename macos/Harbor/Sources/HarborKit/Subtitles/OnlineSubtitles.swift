import Foundation

/// Which sources a profile searches, and with which keys (Settings › Subtitles › Sources).
public struct SubtitleSourcePrefs: Sendable, Equatable {
    public var openSubtitles = true
    public var addons = true
    public var wyzie = false
    public var subdl = false
    public var subsource = false
    public var keys: SubtitleKeys

    public init(settings: JSON.Object?, keys: SubtitleKeys = .init()) {
        let on = settings?.object("subProvidersEnabled")
        openSubtitles = on?.bool("opensubtitles") ?? true
        addons = on?.bool("addons") ?? true
        wyzie = on?.bool("wyzie") ?? false
        subdl = on?.bool("subdl") ?? false
        subsource = on?.bool("subsource") ?? false
        self.keys = keys
    }

    /// The keyed ones that can really be asked.
    var extras: Bool { (subdl && keys.subdl != nil) || (subsource && keys.subsource != nil) }
}

/// What the providers said lately, and which want to be left alone. One for the app's life.
public actor SubtitleProviderMemory {
    private var until: [OnlineSubtitle.Source: Date] = [:]
    private var answers: [String: (expires: Date, items: [OnlineSubtitle])] = [:]
    public init() {}

    func pause(_ s: OnlineSubtitle.Source, for seconds: Double) { until[s] = Date(timeIntervalSinceNow: max(1, seconds)) }
    func isPaused(_ s: OnlineSubtitle.Source) -> Bool { until[s].map { $0 > .now } ?? false }

    /// A month for what was found and six hours for nothing, as the released app keeps them.
    func keep(_ items: [OnlineSubtitle], _ key: String) {
        if answers.count > 200 { answers.removeAll() }
        answers[key] = (Date(timeIntervalSinceNow: items.isEmpty ? 6 * 3600 : 30 * 86400), items)
    }
    func kept(_ key: String) -> [OnlineSubtitle]? { answers[key].flatMap { $0.expires > .now ? $0.items : nil } }
}

/// Every online source at once: the add-ons, OpenSubtitles, Wyzie, SubDL, SubSource, Podnapisi and
/// Gestdown (searchSubtitles in subtitles/search.ts).
public struct OnlineSubtitles: Sendable {
    let http: any SubtitleHTTP
    let prefs: SubtitleSourcePrefs
    let memory: SubtitleProviderMemory
    private static let openSubtitles = "https://opensubtitles-v3.strem.io"

    public init(prefs: SubtitleSourcePrefs, memory: SubtitleProviderMemory, http: any SubtitleHTTP = URLSessionSubtitleHTTP()) {
        self.prefs = prefs; self.memory = memory; self.http = http
    }

    /// The whole list so far, in order, each time a source answers. `everywhere` also asks Podnapisi
    /// and Gestdown when no key is in use, as a search by hand does; `again` passes over what is kept.
    /// `byFile`: only those that can find one by the film's fingerprint. `left` hears how many are still out.
    public func run(_ q: SubtitleQuery, addons: [Addon], film: ReleaseTags?, everywhere: Bool = false, again: Bool = false, byFile: Bool = false,
                    timeout: Double = 16, left: (@Sendable (Int) -> Void)? = nil) -> AsyncStream<[OnlineSubtitle]> {
        AsyncStream { out in
            let work = Task {
                let tasks = jobs(q, addons, everywhere: everywhere, again: again, byFile: byFile, timeout: timeout)
                left?(tasks.count)
                var waiting = tasks.count
                var answers = [[OnlineSubtitle]](repeating: [], count: tasks.count)
                await withTaskGroup(of: (Int, [OnlineSubtitle]).self) { group in
                    for (i, job) in tasks.enumerated() { group.addTask { (i, await Self.within(timeout, job) ?? []) } }
                    for await (i, some) in group where !Task.isCancelled {
                        answers[i] = some
                        waiting -= 1
                        left?(waiting)
                        out.yield(SubtitleOrder.list(answers.flatMap(\.self), langs: q.langs, film: film, standIn: http.isStandIn))
                    }
                }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    typealias Job = @Sendable () async -> [OnlineSubtitle]?

    private func jobs(_ q: SubtitleQuery, _ addons: [Addon], everywhere: Bool, again: Bool, byFile: Bool, timeout: Double) -> [Job] {
        let i = q.byImdb, p = SubtitleProviders(http: http, keys: prefs.keys, memory: memory)
        var out: [Job] = []
        // Those that need no key are otherwise for a search by hand: they stand in while its address doesn't answer.
        if prefs.openSubtitles, !byFile {
            out.append {
                if let found = await openSubtitles(i) { return found }
                // Asked below as it is.
                guard !everywhere, !prefs.extras else { return nil }
                async let first = q.hash == nil ? kept(.podnapisi, i, again: again) { await p.podnapisi(i) } : nil
                async let second = i.isSeries ? kept(.gestdown, i, again: again) { await p.gestdown(i) } : nil
                let (a, b) = await (first, second)
                return (a ?? []) + (b ?? [])
            }
        }
        // With no id to go by, Wyzie is the one that can look by name.
        if !byFile, prefs.wyzie || (everywhere && q.imdb == nil && q.title != nil) { out.append { await p.wyzie(i) } }
        if prefs.addons, !byFile { for a in addons { out.append { await addon(a, q, timeout: timeout) } } }
        if everywhere || prefs.extras || q.hash != nil {
            // By the file alone, only Podnapisi has something to add.
            let all = everywhere || prefs.extras
            func add(_ s: OnlineSubtitle.Source, _ ask: @escaping @Sendable () async -> [OnlineSubtitle]?) {
                out.append { await kept(s, i, again: again, ask) }
            }
            add(.podnapisi) { await p.podnapisi(i) }
            if prefs.subdl, prefs.keys.subdl != nil { add(.subdl) { await p.subdl(i) } }
            if all, i.isSeries { add(.gestdown) { await p.gestdown(i) } }
            if prefs.subsource, prefs.keys.subsource != nil { add(.subsource) { await p.subsource(i) } }
        }
        return out
    }

    private func kept(_ s: OnlineSubtitle.Source, _ q: SubtitleQuery, again: Bool, _ ask: () async -> [OnlineSubtitle]?) async -> [OnlineSubtitle]? {
        let key = "\(s.rawValue)|\(q.tt ?? "")|\(q.tmdb ?? "")|\(q.type)|\(q.title?.lowercased() ?? "")|\(q.year ?? 0)|\(q.season ?? -1)|\(q.episode ?? -1)|\(q.wanted.sorted())|\(q.hash ?? "")|\(q.file?.lowercased() ?? "")"
        if !again, let have = await memory.kept(key) { return have }
        guard await !memory.isPaused(s), let new = await ask(), !Task.isCancelled else { return nil }
        await memory.keep(new, key)
        return new
    }

    public static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    // MARK: OpenSubtitles and the add-ons

    private func rows(_ url: String, timeout: Double, local: Bool = false) async -> [JSON.Object]? {
        guard let r = try? await http.get(HTTPRequest("GET", url, headers: ["Accept": "application/json"]), timeout: timeout, limit: 8 << 20, local: local), r.ok else { return nil }
        return (r.json?.object?["subtitles"]?.array ?? []).compactMap(\.object)
    }

    /// Nil when it didn't answer.
    private func openSubtitles(_ q: SubtitleQuery) async -> [OnlineSubtitle]? {
        guard let imdb = q.imdb, !imdb.isEmpty else { return [] }
        let tt = imdb.hasPrefix("tt") ? imdb : "tt" + imdb
        let path = q.episode.map { "series/\(tt):\(q.season ?? 1):\($0)" } ?? "\(q.type)/\(tt)"
        var seen = Set<String>(), count: [String: Int] = [:]
        return await rows("\(Self.openSubtitles)/subtitles/\(path).json", timeout: 12)?.compactMap { o in
            guard let url = o["url"]?.string, !url.isEmpty, seen.insert("\(o["lang"]?.text ?? "")|\(url)").inserted else { return nil }
            let lang = SubLang.normalize(o["lang"]?.text), id = o["id"]?.text
            count[lang, default: 0] += 1
            var s = OnlineSubtitle(id: "os3:\(id ?? url)", url: url, lang: lang, source: .opensubtitles)
            s.title = "OpenSubtitles V3 #\(count[lang]!)"
            s.format = o["SubFormat"]?.string.flatMap { $0.isEmpty ? nil : $0.lowercased() }
            s.encoding = o["encoding"]?.string
            s.fps = o["fps"]?.looseDouble
            s.release = o["m"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            s.classify(o, [o["m"]?.string, id, url])
            return s
        }
    }

    private static let prefixes = ["kitsu", "mal", "anidb", "anilist", "tt", "tmdb"]

    private func addon(_ a: Addon, _ q: SubtitleQuery, timeout: Double) async -> [OnlineSubtitle] {
        guard a.has("subtitles") else { return [] }
        let known = q.ids.enumerated().sorted { x, y in
            let l = Self.prefixes.firstIndex(where: x.element.hasPrefix) ?? 999, r = Self.prefixes.firstIndex(where: y.element.hasPrefix) ?? 999
            return l != r ? l < r : x.offset < y.offset
        }.map(\.element)
        var own = q.id.map(JS.trim).flatMap { $0.isEmpty ? nil : $0 } ?? q.imdb.map { $0.hasPrefix("tt") ? $0 : "tt" + $0 }
        if let s = q.season, let e = q.episode, let b = own, !b.contains(/:\d+:\d+$/) { own = "\(b):\(s):\(e)" }
        // One that doesn't list this kind of title is asked anyway: many manifests say too little.
        guard let first = known.first(where: { a.serves("subtitles", type: q.type, id: $0) }) ?? own.flatMap({ a.serves("subtitles", type: q.type, id: $0) ? $0 : nil })
                ?? known.first(where: { $0.hasPrefix("tt") }) ?? own ?? known.first else { return [] }
        // Then the title's other ids, for one that takes them all and only knows IMDb's.
        let others = q.ids.filter { $0 != first && a.serves("subtitles", type: q.type, id: $0) }
        var tries: [String] = []
        for id in [first] + others.filter({ $0.hasPrefix("tt") }) + others.filter({ !$0.hasPrefix("tt") }) where !tries.contains(id) { tries.append(id) }

        var extra: [String] = []
        if let h = q.hash, !h.isEmpty { extra.append("videoHash=" + SubtitleProviders.component(h)) }
        if let s = q.size { extra.append("videoSize=\(s)") }
        if let f = q.file, !f.isEmpty { extra.append("filename=" + SubtitleProviders.component(f)) }
        let local = SubtitleAddress.isLocalAddon(a.base, addon: a.base), end = Date(timeIntervalSinceNow: timeout)
        var found: [JSON.Object] = []
        for id in tries.prefix(3) where found.isEmpty && end > .now && !Task.isCancelled {
            let left = end.timeIntervalSinceNow, path = "subtitles/\(q.type)/\(id)"
            if !extra.isEmpty {
                found = await rows(addonURL(a.base, "\(path)/\(extra.joined(separator: "&")).json"), timeout: min(4, max(1.5, left / 3)), local: local) ?? []
            }
            // The film's details confuse some servers; without them they answer.
            if found.isEmpty { found = await rows(addonURL(a.base, "\(path).json"), timeout: max(1, end.timeIntervalSinceNow), local: local) ?? [] }
        }
        let slug = a.name.lowercased().replacing(/[^a-z0-9]/, with: "-"), shown = q.shownTitle
        return found.enumerated().compactMap { i, o in
            guard let url = o["url"]?.string, !url.isEmpty, SubLang.isPlausible(o["lang"]?.text) else { return nil }
            let trusted = SubtitleAddress.isLocalAddon(url, addon: a.base)
            guard trusted || SubtitleAddress.isSafe(url) else { return nil }
            let id = o["id"]?.text.flatMap { $0.isEmpty ? nil : $0 }
            var s = OnlineSubtitle(id: "\(slug)-\(id ?? "\(i)")", url: url, lang: SubLang.normalize(o["lang"]?.text), source: .addon)
            func said(_ k: String) -> String? { o[k]?.string.map(JS.trim).flatMap { $0.isEmpty ? nil : $0 } }
            s.title = a.name
            s.displayTitle = shown
            s.label = said("label")
            s.format = o["SubFormat"]?.string.flatMap { $0.isEmpty ? nil : $0.lowercased() }
            s.release = o["m"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            s.fps = Self.fps(o["fps"], o["m"]?.string)
            s.author = said("author") ?? said("uploader")
            s.classify(o, [o["m"]?.string, o["name"]?.string, id, url])
            s.localTrusted = trusted ? true : nil
            s.upstream = Self.upstream([o["provider"]?.string, o["source"]?.string, o["name"]?.string, o["addon"]?.string, id, url])
            return s
        }
    }

    private static let subdl = JSRegex(#"(?:^|[^a-z])sub[ ._-]*dl(?:[^a-z]|$)|subdl\.com|subdl\.strem\."#, "i")
    private static let subsource = JSRegex(#"(?:^|[^a-z])sub[ ._-]*source(?:[^a-z]|$)|subsource\.(?:net|strem\.)"#, "i")
    /// Many add-ons pass on another service's subtitles; the list names that one.
    static func upstream(_ words: [String?]) -> String? {
        for case let w? in words {
            if subdl.test(w) { return "SubDL" }
            if subsource.test(w) { return "Subsource" }
        }
        return nil
    }

    private static let named = JSRegex(#"(?:^|[^\d])((?:1[0-9]|[2-9][0-9]|1[01][0-9])(?:\.\d{1,3})?)\s*fps\b"#, "i")
    static func fps(_ v: JSON?, _ label: String?) -> Double? {
        if let n = v?.looseDouble, (10...120).contains(n) { return n }
        return label.flatMap { named.groups($0)?[1] }.flatMap { Double($0) }.flatMap { (10...120).contains($0) ? $0 : nil }
    }
}

private extension SubtitleQuery {
    /// "The Wire · S01E02 · BluRay · 1080p", for a subtitle that says nothing of itself (subtitleContextTitle).
    var shownTitle: String? {
        var parts: [String] = []
        if let t = title.map(JS.trim), t.length > 3 { parts.append(t) }
        if let s = season, let e = episode { parts.append(String(format: "S%02dE%02d", s, e)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension OnlineSubtitle {
    private static let sdh = JSRegex(#"(?:^|\s)(?:sdh|hearing impaired|closed captions?)(?:\s|$)"#, "u")
    private static let forced = JSRegex(#"(?:^|\s)(?:forced|foreign parts?)(?:\s|$)"#, "u")
    private static let foreign = JSRegex(#"(?:^|\s)foreign (?:only|parts?)(?:\s|$)"#, "u")
    private static let machine = JSRegex(#"(?:^|\s)(?:machine|ai) translat(?:ed|ion)(?:\s|$)"#, "u")
    private static let marks = JSRegex(#"[._\-/\\()[\]]+"#, "u"), spaces = JSRegex(#"\s+"#, "u")

    /// What kind it is: the provider's word first, then its name's (provider-classification.ts).
    mutating func classify(_ o: JSON.Object, _ labels: [String?]) {
        let words = JS.trim(Self.spaces.replacingAll(in: Self.marks.replacingAll(in: JS.lowercased(labels.compactMap(\.self).filter { !JS.trim($0).isEmpty }.joined(separator: " ")), with: " "), with: " "))
        func said(_ keys: String..., or: JSRegex) -> Bool? {
            for k in keys {
                switch o[k] {
                case .bool(let b): return b
                case .number(let n) where Double(n) == 0 || Double(n) == 1: return Double(n) == 1
                case .string(let s):
                    let t = JS.lowercased(JS.trim(s))
                    if ["true", "yes", "1"].contains(t) { return true }
                    if ["false", "no", "0"].contains(t) { return false }
                default: break
                }
            }
            return or.test(words) ? true : nil
        }
        hearingImpaired = said("hearingImpaired", "hearing_impaired", "hi", "sdh", or: Self.sdh)
        forced = said("forced", or: Self.forced)
        foreignOnly = said("foreignOnly", "foreign_only", "foreignParts", "foreign_parts", or: Self.foreign)
        machineTranslated = said("machineTranslated", "machine_translated", "aiTranslated", "ai_translated", or: Self.machine)
    }
}
