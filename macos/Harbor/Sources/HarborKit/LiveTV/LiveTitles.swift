import Foundation

/// The film or show a channel or a programme is, as far as a card needs it.
public struct LiveTitle: Codable, Hashable, Sendable {
    public var id: String
    public var type: String
    public var name: String
    public var poster: String?
    public var background: String?

    public init(id: String, type: String, name: String, poster: String? = nil, background: String? = nil) {
        self.id = id; self.type = type; self.name = name; self.poster = poster; self.background = background
    }

    init(_ m: Meta) { self.init(id: m.id, type: m.type, name: m.name, poster: m.poster, background: m.background) }

    public var picture: String? { background ?? poster }
    public var meta: Meta { Meta(id: id, type: type, name: name, poster: poster, background: background) }
}

/// Which films and shows the channels and programmes of a playlist are (channel-hydration.ts). Asked once
/// a week for each name, what was not found as well as what was; a few at a time, since a page has dozens.
public actor LiveTitles {
    struct Kept: Codable, Sendable { var title: LiveTitle?; var at: Int }
    static let week = 7 * 24 * 3_600_000, most = 5000, atOnce = 6

    private let http: HTTPClient
    private let file: URL?
    private let clock: @Sendable () -> Int
    private var kept: [String: Kept] = [:]
    private var read = false
    private var asking: [String: Task<LiveTitle?, Never>] = [:]
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var saving: Task<Void, Never>?

    public init(http: HTTPClient, file: URL?, clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }) {
        self.http = http; self.file = file; self.clock = clock
    }

    /// What to look a channel up by: the programme that is on where the card leads with it, else its own
    /// name. Nil where it can't be a title: news, sport and the like, and what is too short to tell.
    public nonisolated static func key(_ c: LiveChannel, programme: String?) -> String? {
        guard ChannelTitle.isLikely(c), let (words, _) = ChannelTitle.query(programme ?? c.name), ChannelTitle.tells(words) else { return nil }
        return words
    }

    /// Nil when no title has that name, or nothing answered: that is asked again the next time.
    public func title(_ key: String) async -> LiveTitle? {
        load()
        if let k = kept[key], clock() - k.at < Self.week { return k.title }
        if let t = asking[key] { return await t.value }
        let t = Task { await look(key) }
        asking[key] = t
        let found = await t.value
        asking[key] = nil
        return found
    }

    public func clear() {
        kept = [:]; read = true
        saving?.cancel()
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private func look(_ key: String) async -> LiveTitle? {
        if running >= Self.atOnce { await withCheckedContinuation { waiting.append($0) } } else { running += 1 }
        defer { if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() } }
        var answered = true
        for type in ["series", "movie"] {
            guard let all = try? await http.getObject("\(Stremio.cinemeta)/catalog/\(type)/top/search=\(key.queryEncoded).json") else { answered = false; continue }
            guard let hit = ChannelTitle.best((all["metas"]?.array ?? []).compactMap { Meta(json: $0) }, key) else { continue }
            // The list has only the poster; the wide picture is with the title itself.
            let whole = try? await http.getObject("\(Stremio.cinemeta)/meta/\(type)/\(hit.id).json")
            var title = LiveTitle(whole?["meta"].flatMap { Meta(json: $0) } ?? hit)
            if title.type.isEmpty { title.type = type }
            keep(key, title)
            return title
        }
        if answered { keep(key, nil) }
        return nil
    }

    private func keep(_ key: String, _ title: LiveTitle?) {
        kept[key] = Kept(title: title, at: clock())
        guard file != nil, saving == nil else { return }
        saving = Task {
            try? await Task.sleep(for: .seconds(1.5))
            saving = nil
            if !Task.isCancelled { save() }
        }
    }

    func save() {
        guard let file else { return }
        if kept.count > Self.most { kept = Dictionary(uniqueKeysWithValues: kept.sorted { $0.value.at > $1.value.at }.prefix(Self.most).map { ($0.key, $0.value) }) }
        try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
    }

    private func load() {
        guard !read else { return }
        read = true
        guard let file, let data = try? Data(contentsOf: file), let had = try? JSONDecoder().decode([String: Kept].self, from: data) else { return }
        let now = clock()
        kept = had.filter { now - $0.value.at < Self.week }
    }
}
