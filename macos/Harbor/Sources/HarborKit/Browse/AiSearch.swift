import Foundation

// Search in plain words: a language model names titles, and the ones that exist are shown
// (lib/ai-search.ts, ai-models.ts, jina-search.ts, keenable-search.ts). The viewer's own key pays
// for it, so nothing is asked until they ask.

/// A model that can be picked.
public struct AiModel: Hashable, Sendable, Identifiable {
    /// Who made it, or Groq, which runs others' models.
    public enum Maker: String, CaseIterable, Sendable {
        case openai, anthropic, gemini, meta, mistral, deepseek, xai, qwen, moonshot, nvidia, groq
        public var name: String {
            switch self {
            case .openai: "OpenAI"
            case .anthropic: "Anthropic"
            case .gemini: "Google"
            case .meta: "Meta"
            case .mistral: "Mistral AI"
            case .deepseek: "DeepSeek"
            case .xai: "xAI"
            case .qwen: "Alibaba"
            case .moonshot: "Moonshot AI"
            case .nvidia: "NVIDIA"
            case .groq: "Groq"
            }
        }
    }

    public var id: String
    public var label: String
    public var maker: Maker
    public var free = false
    public var recommended = false

    init(_ id: String, _ label: String, _ maker: Maker, free: Bool = false, recommended: Bool = false) {
        self.id = id; self.label = label; self.maker = maker; self.free = free; self.recommended = recommended
    }

    public static let usual = "google/gemma-4-26b-a4b-it:free"

    public static let openRouter: [AiModel] = [
        .init(usual, "Gemma 4 26B", .gemini, free: true, recommended: true),
        .init("openai/gpt-oss-20b:free", "GPT-OSS 20B", .openai, free: true),
        .init("nvidia/nemotron-3-super-120b-a12b:free", "Nemotron 3 Super 120B", .nvidia, free: true),
        .init("nvidia/nemotron-3-nano-30b-a3b:free", "Nemotron 3 Nano 30B", .nvidia, free: true),
        .init("google/gemini-3.1-flash-lite", "Gemini 3.1 Flash Lite", .gemini, recommended: true),
        .init("google/gemini-3.5-flash", "Gemini 3.5 Flash", .gemini),
        .init("anthropic/claude-haiku-4.5", "Claude Haiku 4.5", .anthropic, recommended: true),
        .init("anthropic/claude-sonnet-5", "Claude Sonnet 5", .anthropic),
        .init("openai/gpt-4o-mini", "GPT-4o mini", .openai),
        .init("openai/gpt-5.6-sol", "GPT-5.6 Sol", .openai),
        .init("deepseek/deepseek-v4-flash", "DeepSeek V4 Flash", .deepseek),
        .init("qwen/qwen3.6-flash", "Qwen 3.6 Flash", .qwen),
        .init("x-ai/grok-4.5", "Grok 4.5", .xai),
        .init("mistralai/mistral-medium-3-5", "Mistral Medium 3.5", .mistral),
        .init("meta-llama/llama-4-maverick", "Llama 4 Maverick", .meta),
        .init("moonshotai/kimi-k2.5", "Kimi K2.5", .moonshot),
    ]

    public static let groq: [AiModel] = [
        .init("llama-3.3-70b-versatile", "Llama 3.3 70B Versatile", .groq, free: true, recommended: true),
        .init("meta-llama/llama-4-scout-17b-16e-instruct", "Llama 4 Scout 17B", .groq, free: true, recommended: true),
        .init("meta-llama/llama-4-maverick-17b-128e-instruct", "Llama 4 Maverick 17B", .groq, free: true),
        .init("moonshotai/kimi-k2-instruct", "Kimi K2 Instruct", .groq, free: true),
        .init("openai/gpt-oss-120b", "GPT-OSS 120B", .groq, free: true, recommended: true),
        .init("openai/gpt-oss-20b", "GPT-OSS 20B", .groq, free: true),
        .init("qwen/qwen3-32b", "Qwen 3 32B", .groq, free: true),
        .init("llama-3.1-8b-instant", "Llama 3.1 8B Instant", .groq, free: true),
    ]

    /// Models that went, and what stands in for each.
    private static let moved = [
        "google/gemini-flash-1.5": "google/gemini-3.1-flash-lite", "google/gemini-flash-1.5-8b": "google/gemini-3.1-flash-lite",
        "google/gemini-pro-1.5": "google/gemini-3.5-flash", "google/gemini-2.0-flash-001": "google/gemini-3.5-flash",
        "google/gemma-3-27b-it:free": usual, "deepseek/deepseek-chat-v3-0324:free": usual, "meta-llama/llama-3.3-70b-instruct:free": usual, "qwen/qwen-2.5-72b-instruct:free": usual,
        "anthropic/claude-3.5-sonnet": "anthropic/claude-sonnet-5", "anthropic/claude-3.7-sonnet": "anthropic/claude-sonnet-5", "anthropic/claude-3.5-haiku": "anthropic/claude-haiku-4.5",
        "x-ai/grok-2-1212": "x-ai/grok-4.5",
    ]
    static func current(_ id: String) -> String { moved[id] ?? id }

    /// The model of an id, one typed by hand too.
    public static func of(_ id: String) -> AiModel {
        if let m = openRouter.first(where: { $0.id == id }) ?? groq.first(where: { $0.id == id }) { return m }
        let low = id.lowercased()
        let makers: [String: Maker] = ["openai": .openai, "anthropic": .anthropic, "google": .gemini, "meta-llama": .meta, "mistralai": .mistral, "deepseek": .deepseek,
                                       "x-ai": .xai, "qwen": .qwen, "moonshotai": .moonshot, "nvidia": .nvidia, "groq": .groq]
        let maker = low.hasPrefix("llama-") || low.hasPrefix("llama3-") ? .groq : makers[String(low.prefix { $0 != "/" })] ?? .openai
        return AiModel(id, id, maker)
    }

    /// Newer Claude models refuse a temperature.
    static func takesTemperature(_ id: String) -> Bool { id.prefixMatch(of: /anthropic\/claude-(?:opus|sonnet)-(?:4[.\-][678]|5)/) == nil }
    /// Whether the answer's shape can be asked for.
    static func takesSchema(_ id: String) -> Bool {
        !id.hasSuffix(":free") && ["openai/gpt-4o", "openai/gpt-5", "anthropic/claude-", "google/gemini-3", "google/gemini-2", "deepseek/deepseek-v4"].contains { id.hasPrefix($0) }
    }
}

/// The profile's choices for it, without the keys.
public struct AiChoice: Hashable, Sendable {
    public enum Service: String, Sendable {
        case openRouter = "openrouter", groq
        /// The sealed setting its key is kept in.
        public var keyField: String { self == .groq ? "aiGroqKey" : "aiSearchKey" }
        public var name: String { self == .groq ? "Groq" : "OpenRouter" }
        public var models: [AiModel] { self == .groq ? AiModel.groq : AiModel.openRouter }
        public var usual: String { self == .groq ? AiModel.groq[0].id : AiModel.usual }
    }
    public enum Web: String, Sendable {
        case jina, keenable
        public var keyField: String { self == .jina ? "jinaKey" : "keenableKey" }
    }

    public var service: Service
    public var model: String
    /// Where the answer is grounded in what the web says now; nil without that.
    public var web: Web?
    public var webSource: Web

    public init(settings: JSON.Object?) {
        let kept = AiModel.current(settings?.content("aiSearchModel")?.trimmingCharacters(in: .whitespaces) ?? "")
        service = settings?.content("aiSearchProvider").flatMap(Service.init) ?? (!kept.isEmpty && AiModel.of(kept).maker == .groq ? .groq : .openRouter)
        model = kept.isEmpty ? service.usual : kept
        webSource = settings?.content("aiWebSource").flatMap(Web.init) ?? .jina
        web = settings?.bool("aiWebSearch") == true ? webSource : nil
    }

    /// The model to go on with at another service: the one picked, if it is that service's too.
    public func model(at s: Service) -> String { (AiModel.of(model).maker == .groq) == (s == .groq) ? model : s.usual }
}

/// Why nothing came of it, in words the viewer can act on. `detail` is the service's own.
public struct AiFailure: Error, Hashable, Sendable {
    public enum Why: Hashable, Sendable { case rejected, noCredit, noModel, tooBig, busy, unusable, status(Int), unreachable }
    public var why: Why
    public var detail: String?

    init(_ why: Why, _ detail: String? = nil) { self.why = why; self.detail = detail }

    static func of(_ status: Int, _ body: String) -> AiFailure {
        let why: Why = switch status { case 401: .rejected; case 402: .noCredit; case 404: .noModel; case 413: .tooBig; case 429: .busy; case 0: .unreachable; default: .status(status) }
        // Services answer {"error": {"message": …}}; anything else is cut short.
        let said = (try? JSON(parsing: body))?["error"]?["message"]?.content ?? body
        let d = said.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140)
        return AiFailure(why, d.isEmpty ? nil : String(d))
    }
}

public struct AiPick: Hashable, Sendable, Identifiable {
    public var meta: Meta
    /// Set where one episode was asked for.
    public var episode: SeasonEpisode?
    public var episodeTitle: String?
    public var id: String { episode.map { "\(meta.id):\($0.season):\($0.episode)" } ?? meta.id }
}

public struct AiSearch: Sendable {
    struct Named: Hashable, Sendable { var title: String; var year: Int?; var type: String?; var episode: SeasonEpisode?; var episodeTitle: String? }

    private let http: HTTPClient
    private let catalogue: HTTPClient

    /// `http` reaches the model and the web; `catalogue` Cinemeta, where the titles are looked up.
    public init(http: HTTPClient, catalogue: HTTPClient) { self.http = http; self.catalogue = catalogue }

    static let most = 12

    /// `key` pays for the model, `webKey` lifts the web source's limit and may be missing.
    public func find(_ query: String, choice: AiChoice, key: String, webKey: String? = nil) async throws -> [AiPick] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines), key = key.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !key.isEmpty else { return [] }
        let web = choice.web == nil ? nil : await context(q, from: choice.webSource, key: webKey)
        try Task.checkCancellation()
        return await look(up: try await ask(q, choice, key, web))
    }

    // MARK: The model

    func ask(_ q: String, _ choice: AiChoice, _ key: String, _ web: String?) async throws -> [Named] {
        let schema = AiModel.takesSchema(choice.model)
        var system = Self.prompt
        if let web, !web.isEmpty { system += "\n\nLive web context for this query (use it when relevant, fall back to your own knowledge otherwise):\n" + web }
        if schema { system += "\n\nReturn the array under a top-level \"results\" key, as {\"results\": [ ... ]}." }
        var body: JSON.Object = ["model": .string(choice.model), "max_tokens": 2000]
        if AiModel.takesTemperature(choice.model) { body["temperature"] = 0.4 }
        if schema { body["response_format"] = Self.shape }
        body["messages"] = .array([["role": "system", "content": .string(system)], ["role": "user", "content": .string(q)]])
        return Self.read(try await answer(body, choice, key))
    }

    /// What the model says to a request, or why it says nothing.
    private func answer(_ body: JSON.Object, _ choice: AiChoice, _ key: String) async throws -> String {
        var headers = ["Authorization": "Bearer \(key)"]
        if choice.service == .openRouter { headers["HTTP-Referer"] = "https://github.com/Xhadou/Harbor"; headers["X-Title"] = "Harbor" }
        let url = choice.service == .groq ? "https://api.groq.com/openai/v1/chat/completions" : "https://openrouter.ai/api/v1/chat/completions"
        let r: HTTPResponse
        do { r = try await http.send(.json("POST", url, .object(body), headers: headers)) } catch let e as CancellationError { throw e } catch { throw AiFailure(.unreachable) }
        guard r.ok else { throw AiFailure.of(r.status, r.text) }
        if let e = r.json?["error"]?.object { throw AiFailure.of(e.int("code") ?? 0, e.content("message") ?? "") }
        guard let said = r.json?["choices"]?.array?.first?["message"]?["content"]?.string, !said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AiFailure(.unusable) }
        return said
    }

    // MARK: One episode of a show

    /// The episodes of a show that `q` describes, likeliest first; only ones among `all` (lib/ai-episode-search.ts).
    public func episodes(_ q: String, of show: String, among all: [Video], choice: AiChoice, key: String) async throws -> [SeasonEpisode] {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines), key = key.trimmingCharacters(in: .whitespaces), all = all.filter { $0.season >= 1 }
        guard !q.isEmpty, !key.isEmpty, !all.isEmpty else { return [] }
        func line(_ v: Video, _ words: Bool) -> String { "s\(v.season)e\(v.episode): \(v.name ?? "")" + (words ? v.overview.map { " - " + $0 } ?? "" : "") }
        let whole = all.map { line($0, true) }.joined(separator: "\n")
        // A long show's plots don't fit: its titles alone then.
        let list = whole.utf16.count <= 24_000 ? whole : String(all.map { line($0, false) }.joined(separator: "\n").prefix(48_000))
        var body: JSON.Object = ["model": .string(choice.model), "max_tokens": 400]
        if AiModel.takesTemperature(choice.model) { body["temperature"] = 0.3 }
        body["messages"] = .array([["role": "system", "content": .string(Self.episodePrompt)],
                                   ["role": "user", "content": .string("Show: \(show)\nAvailable episodes (use these exact season and episode numbers):\n\(list)\n\nWhich episode does this describe: \(q)")]])
        let said = try await answer(body, choice, key), there = Set(all.map { SeasonEpisode(season: $0.season, episode: $0.episode) })
        var seen = Set<SeasonEpisode>()
        return (Self.array(in: said).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap(\.object).compactMap { o in
            guard let s = o.int("season"), let e = o.int("episode") else { return nil }
            let at = SeasonEpisode(season: s, episode: e)
            return there.contains(at) && seen.insert(at).inserted ? at : nil
        }
    }

    static let episodePrompt = "You are an expert on television and anime. A viewer describes an episode from vague memory: a plot point, a scene, a quote, a character moment, or a meme. Identify which episode they mean. Lean on your own knowledge of the show first, then ground the answer in the provided list, which holds the exact seasons, episode numbers, and titles that are available (a short synopsis may follow the title, but it is often brief and omits subplots, so trust your own knowledge of the show when the synopsis does not mention the detail). Reply with ONLY a JSON array (no prose, no markdown) of up to 5 episodes, most likely first, each {\"season\": number, \"episode\": number}. Only return season/episode pairs that appear in the list. If nothing plausibly matches, reply with []."

    // MARK: What others wrote, in the viewer's language

    /// Texts as `instructions` ask, each between its own tags; nil for one the model left out.
    public func rewrite(_ texts: [String], _ instructions: String, choice: AiChoice, key: String) async -> [String?] {
        var body: JSON.Object = ["model": .string(choice.model), "max_tokens": 6000]
        if AiModel.takesTemperature(choice.model) { body["temperature"] = 0.2 }
        body["messages"] = .array([["role": "system", "content": .string(instructions)],
                                   ["role": "user", "content": .string(texts.enumerated().map { "<r\($0 + 1)>\($1)</r\($0 + 1)>" }.joined(separator: "\n"))]])
        guard let said = try? await answer(body, choice, key.trimmingCharacters(in: .whitespaces)) else { return texts.map { _ in nil } }
        return texts.indices.map { i in
            guard let from = said.range(of: "<r\(i + 1)>"), let to = said.range(of: "</r\(i + 1)>", range: from.upperBound..<said.endIndex) else { return nil }
            return String(said[from.upperBound..<to.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        }
    }

    /// The titles in an answer, however the model wrapped them.
    static func read(_ said: String) -> [Named] {
        let whole = try? JSON(parsing: said.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let list = whole?["results"]?.array ?? array(in: said).flatMap({ try? JSON(parsing: $0) })?.array else { return [] }
        var out: [Named] = [], seen = Set<String>()
        for o in list.compactMap(\.object) {
            guard let title = o["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty, seen.insert(title.lowercased()).inserted else { continue }
            let type = o["type"]?.string.flatMap { ["movie", "series"].contains($0) ? $0 : nil }
            let ep: SeasonEpisode? = if let s = o.int("season"), let e = o.int("episode") { SeasonEpisode(season: s, episode: e) } else { nil }
            out.append(Named(title: title, year: o.int("year"), type: type, episode: ep, episodeTitle: o["episodeTitle"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty))
            if out.count == most { break }
        }
        return out
    }

    /// The first array of objects in a text with other words around it.
    static func array(in raw: String) -> String? {
        let s = Array(raw.utf8)
        guard let start = s.indices.first(where: { i in
            guard s[i] == UInt8(ascii: "[") else { return false }
            return s[(i + 1)...].first { ![0x20, 0x0A, 0x0D, 0x09].contains($0) } == UInt8(ascii: "{")
        }) else { return nil }
        var depth = 0, inside = false, escaped = false
        for i in start..<s.count {
            let c = s[i]
            if inside {
                if escaped { escaped = false } else if c == UInt8(ascii: "\\") { escaped = true } else if c == UInt8(ascii: "\"") { inside = false }
                continue
            }
            if c == UInt8(ascii: "\"") { inside = true } else if c == UInt8(ascii: "[") { depth += 1 } else if c == UInt8(ascii: "]") {
                depth -= 1
                if depth == 0 { return String(decoding: s[start...i], as: UTF8.self) }
            }
        }
        return nil
    }

    // MARK: The titles

    /// Each named title as Cinemeta knows it; one it doesn't know was made up, and is left out.
    func look(up named: [Named]) async -> [AiPick] {
        let found = await withTaskGroup(of: (Int, AiPick?).self) { group in
            for (i, n) in named.enumerated() { group.addTask { (i, await pick(n)) } }
            return await group.reduce(into: [Int: AiPick]()) { if let p = $1.1 { $0[$1.0] = p } }
        }
        var seen = Set<String>()
        return named.indices.compactMap { found[$0] }.filter { seen.insert($0.id).inserted }
    }

    private func pick(_ n: Named) async -> AiPick? {
        async let films = titles("movie", n.title), shows = titles("series", n.title)
        guard let m = Self.best(await films + shows, n) else { return nil }
        guard m.type == "series", let e = n.episode else { return AiPick(meta: m) }
        let full = (try? await catalogue.getObject("\(Stremio.cinemeta)/meta/series/\(m.id.queryEncoded).json"))?["meta"].flatMap { Meta(json: $0) }
        let real = full?.videos.first { $0.season == e.season && $0.episode == e.episode }?.name
        return AiPick(meta: m, episode: e, episodeTitle: real?.nonEmpty ?? n.episodeTitle)
    }

    private func titles(_ type: String, _ name: String) async -> [Meta] {
        ((try? await catalogue.getObject("\(Stremio.cinemeta)/catalog/\(type)/top/search=\(name.queryEncoded).json"))?["metas"]?.array ?? []).compactMap { Meta(json: $0) }
    }

    static func best(_ pool: [Meta], _ n: Named) -> Meta? {
        func plain(_ s: String) -> String { String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init)) }
        // A title in another script has nothing left of it: compared as it is then.
        func words(_ s: String) -> String { let p = plain(s); return p.isEmpty ? s.lowercased().trimmingCharacters(in: .whitespaces) : p }
        let target = words(n.title)
        guard !target.isEmpty else { return nil }
        var best: (Meta, Int)?
        for m in pool {
            let name = words(m.name)
            var score = name == target ? 5 : target.count >= 4 && name.contains(target) ? 3 : 0
            if score == 0 { continue }
            if let t = n.type, m.type == t { score += 1 }
            if let y = n.year, m.releaseInfo?.contains(String(y)) == true { score += 1 }
            if score > best?.1 ?? 0 { best = (m, score) }
        }
        return best?.0
    }

    // MARK: What the web says now

    struct Hit: Hashable, Sendable { var title: String; var url: String; var snippet: String }

    /// Without an answer the model goes by what it knows.
    func context(_ q: String, from web: AiChoice.Web, key: String?) async -> String? {
        let key = key?.trimmingCharacters(in: .whitespaces).nonEmpty
        let hits = web == .keenable ? await keenable(q, key) : await jina(q, key)
        return hits.isEmpty ? nil : hits.prefix(8).enumerated().map { "[\($0 + 1)] \($1.title) — \($1.url)\n\($1.snippet)" }.joined(separator: "\n\n")
    }

    private func keenable(_ q: String, _ key: String?) async -> [Hit] {
        let url = "https://api.keenable.ai/v1/search\(key == nil ? "/public" : "")?keenable_title=Harbor"
        let r = try? await http.send(.json("POST", url, ["query": .string(q), "max_results": 8], headers: key.map { ["X-API-Key": $0] } ?? [:]))
        guard let r, r.ok else { return [] }
        return (r.json?["results"]?.array ?? []).compactMap { h -> Hit? in
            guard let link = h["url"]?.string?.trimmingCharacters(in: .whitespaces), Self.isWeb(link) else { return nil }
            let text = (h["snippet"]?.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return Hit(title: h["title"]?.string?.trimmingCharacters(in: .whitespaces).nonEmpty ?? link, url: link, snippet: String(text.prefix(800)))
        }
    }

    /// DuckDuckGo's results through Jina's reader, and the start of the few pages worth reading.
    private func jina(_ q: String, _ key: String?) async -> [Hit] {
        guard let page = await reader("https://html.duckduckgo.com/html/?q=\(q.queryEncoded)", key) else { return [] }
        let hits = Self.hits(page)
        func good(_ h: Hit) -> Bool { ["wikipedia.org", "themoviedb.org", "rottentomatoes.com", "letterboxd.com", "metacritic.com"].contains { h.url.lowercased().contains($0) } }
        let ranked = hits.filter(good) + hits.filter { !good($0) }
        let read = await withTaskGroup(of: (String, String?).self) { group in
            for h in ranked.prefix(3) + ranked.dropFirst(3).filter(good).prefix(1) { group.addTask { (h.url, await reader(h.url, key).map(Self.start)) } }
            return await group.reduce(into: [String: String]()) { if let t = $1.1, !t.isEmpty { $0[$1.0] = t } }
        }
        return hits.map { h in var h = h; h.snippet = read[h.url] ?? h.snippet; return h }
    }

    private func reader(_ url: String, _ key: String?) async -> String? {
        var headers = ["Accept": "text/plain"]
        if let key { headers["Authorization"] = "Bearer \(key)" }
        guard let r = try? await http.send(HTTPRequest("GET", "https://r.jina.ai/" + url, headers: headers)), r.ok else { return nil }
        return r.text
    }

    static func start(_ page: String) -> String {
        let top = page.split(separator: "\n", omittingEmptySubsequences: false).prefix(60).joined(separator: "\n")
        let bare = top.replacing(/!\[[^\]]*\]\([^)]*\)/, with: "").replacing(/\[([^\]]+)\]\([^)]+\)/) { String($0.1) }.replacing(/(?m)^#{1,6}\s+/, with: "")
        return String(bare.prefix(1200)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isWeb(_ u: String) -> Bool { u.hasPrefix("http://") || u.hasPrefix("https://") }

    /// The page a result leads to: DuckDuckGo's own redirects name it in `uddg`. Nil for its adverts.
    static func destination(_ raw: String) -> String? {
        guard let c = URLComponents(string: raw.trimmingCharacters(in: .whitespaces)) else { return nil }
        let to = c.host?.hasSuffix("duckduckgo.com") == true && c.path == "/l/" ? c.queryItems?.first { $0.name == "uddg" }?.value ?? raw : raw
        guard isWeb(to), let host = URLComponents(string: to)?.host, !host.lowercased().hasSuffix("duckduckgo.com") else { return nil }
        return to
    }

    /// The results in the reader's markdown: a heading that links to each, and more links to it beneath.
    static func hits(_ md: String) -> [Hit] {
        let lines = md.split(separator: "\n", omittingEmptySubsequences: false)
        var out: [Hit] = [], seen = Set<String>()
        for (i, line) in lines.enumerated() where out.count < 8 {
            guard let m = line.prefixMatch(of: /\s*##\s*\[([^\]]+)\]\(([^)]+)\)/) else { continue }
            let below = lines[(i + 1)..<min(lines.count, i + 12)].compactMap { $0.prefixMatch(of: /\s*\[([^\]]+)\]\(([^)]+)\)/) }
            guard let url = destination(String(m.2)) ?? below.lazy.compactMap({ destination(String($0.2)) }).first, seen.insert(url).inserted else { continue }
            func clean(_ s: Substring) -> String { s.replacing("*", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            let title = clean(m.1), text = below.lazy.map { clean($0.1) }.first { $0.count > 18 && $0 != title && !$0.hasPrefix("![Image") } ?? title
            if text.count >= 6 { out.append(Hit(title: text, url: url, snippet: String(text.prefix(800)))) }
        }
        return out
    }

    // MARK: What is offered now

    /// The ids a service offers; nil when it doesn't say. Groq says only to a key.
    public func offered(_ s: AiChoice.Service, key: String?) async -> Set<String>? {
        let key = s == .groq ? key?.trimmingCharacters(in: .whitespaces).nonEmpty : nil
        if s == .groq, key == nil { return nil }
        let url = s == .groq ? "https://api.groq.com/openai/v1/models" : "https://openrouter.ai/api/v1/models"
        let headers = key.map { ["Authorization": "Bearer \($0)"] } ?? [:]
        guard let list = (try? await http.getObject(url, headers: headers))?["data"]?.array else { return nil }
        let ids = Set(list.compactMap { $0["id"]?.string })
        return ids.isEmpty ? nil : ids
    }

    /// Those of a list still offered; the whole list where none is.
    public static func kept(_ list: [AiModel], _ offered: Set<String>?) -> [AiModel] {
        guard let offered else { return list }
        let some = list.filter { offered.contains($0.id) }
        return some.isEmpty ? list : some
    }

    private static let prompt = "You are a film and TV discovery engine for a media app. The user describes what they want to watch in natural language. Reply with ONLY a JSON array (no prose, no markdown code fences) of up to 12 specific, real movies or TV shows that best match, most relevant first. Each element is an object: {\"title\": string, \"year\": number, \"type\": \"movie\" or \"series\"}. If the user is clearly asking about a SPECIFIC EPISODE (by plot, scene, character, quote, or meme, for example 'the seinfeld one about the puffy shirt'), return that show as the first result and add its \"season\" and \"episode\" numbers plus \"episodeTitle\", like {\"title\": \"South Park\", \"type\": \"series\", \"season\": 13, \"episode\": 5, \"episodeTitle\": \"Fishsticks\"}. Use your own knowledge of the show to pick the exact episode. Use the original or most internationally recognized title. When live web context is provided below, treat it as authoritative ground truth for fact-grounded queries (people's filmographies, box office, recency, regional titles, memes, current seasons/episodes): use it as your primary source and cite the exact title/year it mentions rather than guessing from training data."

    private static let shape: JSON = {
        func or(_ t: String) -> JSON { ["type": .array([.string(t), "null"])] }
        let item: JSON = [
            "type": "object", "additionalProperties": false, "required": ["title", "year", "type", "season", "episode", "episodeTitle"],
            "properties": ["title": ["type": "string"], "year": or("number"), "type": ["type": ["string", "null"], "enum": ["movie", "series", .null]],
                           "season": or("number"), "episode": or("number"), "episodeTitle": or("string")],
        ]
        return ["type": "json_schema", "json_schema": ["name": "harbor_suggestions", "strict": true, "schema": [
            "type": "object", "additionalProperties": false, "required": ["results"], "properties": ["results": ["type": "array", "items": item]],
        ]]]
    }()
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
