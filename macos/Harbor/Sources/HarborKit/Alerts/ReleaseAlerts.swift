import Foundation

// Alerts for what is about to come out, sent to Discord, Telegram or Notification Center
// (lib/webhook-engine.ts, lib/calendar.ts `fireWebhook`). Both documents are sealed with the
// profile's sign-ins, as they hold addresses that post to someone's channel.

public enum AlertWay: String, CaseIterable, Sendable { case discord, telegram, desktop }

/// The `webhooks` setting. An edit keeps every field it doesn't know.
public struct AlertSettings: Equatable, Sendable {
    public private(set) var doc: JSON.Object
    public static let sources: [CalendarSource] = [.library, .all, .trakt, .anticipated, .custom]
    public static let kinds = ["notifyMovies", "notifyTv", "notifyAnime"]

    public init(_ doc: JSON.Object?) { self.doc = doc ?? [:] }

    public var discord: String { doc["discordUrl"]?.string?.trimmed ?? "" }
    public var telegram: String { doc["telegramUrl"]?.string?.trimmed ?? "" }
    public var desktop: Bool { doc["desktopEnabled"]?.bool ?? false }
    public func sends(_ s: CalendarSource) -> Bool { doc["sources"]?.object?[s.rawValue]?.bool ?? (s == .library) }
    public func takes(_ kind: String) -> Bool { doc[kind]?.bool ?? true }

    public mutating func put(_ way: AlertWay, _ value: String) { doc[way == .discord ? "discordUrl" : "telegramUrl"] = .string(value.trimmed) }
    public mutating func turn(_ field: String, _ on: Bool) { doc[field] = .bool(on) }
    public mutating func turn(_ s: CalendarSource, _ on: Bool) {
        var all = doc["sources"]?.object ?? [:]
        all[s.rawValue] = .bool(on)
        doc["sources"] = .object(all)
    }

    public func ready(_ way: AlertWay) -> Bool {
        switch way { case .discord: !discord.isEmpty; case .telegram: !telegram.isEmpty; case .desktop: desktop }
    }

    func takes(_ r: Release) -> Bool { takes(r.isAnime ? "notifyAnime" : r.isMovie ? "notifyMovies" : "notifyTv") }

    /// The one address Telegram is reached at, from what @BotFather and the chat gave.
    public static func telegramAddress(token: String, chat: String) -> String {
        let t = token.trimmed, c = chat.trimmed
        return t.isEmpty || c.isEmpty ? "" : "https://api.telegram.org/bot\(t)/sendMessage?chat_id=\(c.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_@"))) ?? c)"
    }

    public static func telegramParts(_ address: String) -> (token: String, chat: String) {
        guard let m = address.firstMatch(of: /bot([^\/]+)\/sendMessage/) else { return ("", "") }
        return (String(m.1), chat(address) ?? "")
    }

    static func chat(_ address: String) -> String? { address.firstMatch(of: /[?&]chat_id=([^&]+)/).map { String($0.1).removingPercentEncoding ?? String($0.1) } }
}

/// One of the `webhookRules`: which releases, and where they are told.
public struct AlertRule: Equatable, Sendable, Identifiable {
    public private(set) var doc: JSON.Object

    public enum Event: String, CaseIterable, Sendable {
        case newMovie, newSeries, newAnime, fromTrackedPerson, fromGenre, fromProvider, fromCountry, fromTraktAnticipated, fromTraktWatchlist, liveTvEvent

        public var label: String {
            switch self {
            case .newMovie: trKey("A new movie comes out")
            case .newSeries: trKey("A new series comes out")
            case .newAnime: trKey("A new anime comes out")
            case .fromTrackedPerson: trKey("Someone I track has a new release")
            case .fromGenre: trKey("A specific genre releases")
            case .fromProvider: trKey("A streamer releases something")
            case .fromCountry: trKey("A country releases something")
            case .fromTraktAnticipated: trKey("Trakt anticipated picks up something")
            case .fromTraktWatchlist: trKey("My Trakt watchlist updates")
            case .liveTvEvent: trKey("A Live TV program is about to start")
            }
        }

        var source: CalendarSource {
            switch self {
            case .fromTraktAnticipated: .anticipated
            case .fromTraktWatchlist: .trakt
            case .fromTrackedPerson, .fromGenre, .fromProvider, .fromCountry: .custom
            default: .all
            }
        }
    }

    public init?(_ j: JSON) {
        guard let o = j.object, o["id"]?.string != nil else { return nil }
        doc = o
    }

    public init(id: String, name: String, event: Event, ways: Set<AlertWay>) {
        doc = ["id": .string(id), "name": .string(name), "enabled": true, "trigger": ["event": .string(event.rawValue)],
               "channels": .object(JSON.Object(AlertWay.allCases.map { ($0.rawValue, .bool(ways.contains($0))) }))]
        if event == .liveTvEvent { leadMinutes = 15; favoritesOnly = true }
    }

    public var id: String { doc["id"]?.string ?? "" }
    public var name: String { get { doc["name"]?.string ?? "" } set { doc["name"] = .string(newValue) } }
    public var on: Bool { get { doc["enabled"]?.bool ?? true } set { doc["enabled"] = .bool(newValue) } }
    /// Nil for one a newer build made.
    public var event: Event? { trigger["event"]?.string.flatMap(Event.init) }
    public var ways: Set<AlertWay> {
        get { Set(AlertWay.allCases.filter { doc["channels"]?.object?[$0.rawValue]?.bool == true }) }
        set { doc["channels"] = .object(JSON.Object(AlertWay.allCases.map { ($0.rawValue, .bool(newValue.contains($0))) })) }
    }
    public var leadMinutes: Int { get { trigger["leadMinutes"]?.looseInt ?? 15 } set { set("leadMinutes", JSON(newValue)) } }
    public var favoritesOnly: Bool { get { trigger["favoritesOnly"]?.bool ?? true } set { set("favoritesOnly", .bool(newValue)) } }
    public var channels: [String] { trigger["channelIds"]?.array?.compactMap(\.string) ?? [] }

    private var trigger: JSON.Object { doc["trigger"]?.object ?? [:] }
    private mutating func set(_ key: String, _ v: JSON) {
        var t = trigger
        t[key] = v
        doc["trigger"] = .object(t)
    }

    /// Another event starts from its own standards; the same one keeps what was chosen for it.
    public mutating func become(_ e: Event) {
        guard event != e else { return }
        let (lead, only) = (leadMinutes, favoritesOnly)
        doc["trigger"] = ["event": .string(e.rawValue)]
        if e == .liveTvEvent { leadMinutes = lead; favoritesOnly = only }
        if e == .fromTrackedPerson { set("personIds", []) }
        if e == .fromGenre { set("genreIds", []); set("mediaType", "movie") }
        if e == .fromProvider { set("providerIds", []) }
        if e == .fromCountry { set("countryCodes", []) }
    }

    // MARK: Which of them (rule-builder.tsx `ChipPicker`)

    private var ticks: String? {
        switch event {
        case .fromTrackedPerson: "personIds"
        case .fromGenre: "genreIds"
        case .fromProvider: "providerIds"
        case .fromCountry: "countryCodes"
        default: nil
        }
    }

    /// The people, genres, services or countries ticked, as the choices are named; none stands for all of them.
    public var ticked: [String] { ticks.flatMap { trigger[$0]?.array }?.compactMap { $0.string ?? $0.looseInt.map(String.init) } ?? [] }

    public mutating func tick(_ id: String) {
        guard let key = ticks else { return }
        let now = trigger[key]?.array ?? [], one: JSON = key == "countryCodes" ? .string(id) : Int(id).map { JSON($0) } ?? .string(id)
        let rest = now.filter { ($0.string ?? $0.looseInt.map(String.init)) != id }
        set(key, .array(rest.count < now.count ? rest : now + [one]))
    }

    /// The genres are of shows, not of films.
    public var ofShows: Bool { get { trigger["mediaType"]?.string == "tv" } set { set("mediaType", .string(newValue ? "tv" : "movie")) } }

    /// The services to choose from, and the countries.
    public static let services: [CalendarChoices.Named] = [
        (8, "Netflix"), (9, "Prime"), (337, "Disney+"), (384, "Max"), (15, "Hulu"), (350, "Apple TV+"), (531, "Paramount+"), (386, "Peacock"), (283, "Crunchyroll"),
    ].map { CalendarChoices.Named(number: $0.0, name: $0.1) }
    public static let countries: [CalendarChoices.Country] = ["US", "GB", "JP", "KR", "FR", "DE", "ES", "IN"].compactMap { c in CalendarChoices.countries.first { $0.id == c } }
    /// How long before a programme, in minutes.
    public static let leads = [5, 10, 15, 30, 60, 120]

    /// What the ticks ask the calendar for; nil without any, where the profile's own custom calendar is meant.
    public var asks: CustomCalendar? {
        let ids = ticked.compactMap(Int.init)
        guard !ticked.isEmpty, let event else { return nil }
        var c = CustomCalendar(settings: nil)
        switch event {
        case .fromTrackedPerson: c.people = ids
        case .fromProvider: c.services = ids
        case .fromCountry: c.countries = ticked
        case .fromGenre:
            c.anyGenre = true
            c.movies = !ofShows; c.shows = ofShows
            // Named as films have them, whichever is meant.
            if ofShows { c.showGenres = ids.compactMap { Genres.movieToTv[$0] }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } } else { c.movieGenres = ids }
        default: return nil
        }
        return c
    }

    func takes(_ r: Release) -> Bool {
        switch event {
        case .newMovie: r.isMovie && !r.isAnime
        case .newSeries: !r.isMovie && !r.isAnime
        case .newAnime: r.isAnime
        case nil: false
        default: true
        }
    }
}

/// What an alert says of one release or programme.
public struct AlertItem: Hashable, Sendable {
    public var id: String
    public var name: String
    public var date: String
    /// The very moment, where that is known.
    public var at: Int?
    public var kind: String
    public var overview = ""
    public var picture: String?
    public var imdb: String?
    /// What pressing it opens.
    public var link: SharedTitle?

    public init(_ r: Release) {
        id = r.id; name = r.label; date = r.date; at = r.at; kind = r.isAnime ? "Anime" : r.isMovie ? "Movie" : "TV"
        overview = r.title.description ?? ""; picture = r.title.poster; imdb = r.title.imdbId ?? (r.title.id.hasPrefix("tt") ? r.title.id : nil)
        link = SharedTitle(type: r.title.type, id: r.title.id)
    }

    public init(channel: String, called: String, logo: String?, program: String, about: String, startMs: Int, date: String) {
        id = "iptv:\(channel):\(startMs)"; name = "\(program) — \(called)"; self.date = date; at = startMs; kind = "TV"; overview = about; picture = logo
    }

    /// A sign for a film, a show or an anime.
    public var mark: String { kind == "Anime" ? "🍙" : kind == "Movie" ? "🎬" : "📺" }
}

public struct AlertMessage: Hashable, Sendable {
    public var text: String
    public var items: [AlertItem]
    public init(text: String, items: [AlertItem] = []) { self.text = text; self.items = items }

    /// What is posted to Discord or Telegram.
    public func body(_ way: AlertWay, to address: String) -> JSON {
        if way == .telegram {
            let lines = [text, ""] + items.prefix(8).map { "\($0.mark) *\($0.name)* · \($0.date)" }
            return ["chat_id": .string(AlertSettings.chat(address) ?? ""), "text": .string(lines.joined(separator: "\n")), "parse_mode": "Markdown", "disable_web_page_preview": true]
        }
        var o: JSON.Object = ["username": "Harbor", "content": .string(text)]
        if !items.isEmpty {
            o["embeds"] = .array(items.prefix(10).map { i in
                var e: JSON.Object = ["title": .string(i.name), "description": .string(String(i.overview.prefix(240))), "color": JSON(i.kind == "Movie" ? 0xd3a064 : 0x7eb6ff),
                                      "fields": [["name": "Release", "value": .string(i.date), "inline": true], ["name": "Type", "value": .string(i.kind), "inline": true]]]
                if let imdb = i.imdb { e["url"] = .string("https://www.imdb.com/title/\(imdb)") }
                if let p = i.picture { e["thumbnail"] = ["url": .string(p)] }
                return .object(e)
            })
        }
        return .object(o)
    }

    /// Nil when it arrived, else why not. The address is never part of it.
    public func post(_ way: AlertWay, to address: String, over http: HTTPClient) async -> String? {
        guard address.lowercased().hasPrefix("https://") else { return "No URL configured" }
        guard let r = try? await http.send(HTTPRequest("POST", address, headers: ["Content-Type": "application/json"], body: body(way, to: address).data)) else { return "Failed" }
        return r.ok ? nil : "HTTP \(r.status)"
    }
}

/// What was told already, by rule and way; the first look at a source only notes what is there.
public struct AlertMemory: Sendable {
    public private(set) var told: [String: String]
    private let store: any Store
    private let key: String

    public init(_ store: any Store, profile: String, today: String) {
        self.store = store
        key = "harbor.alerts.\(profile)"
        let limit = AlertRound.day(today, plus: -60)
        told = Dictionary((store.string(key).flatMap { try? JSON(parsing: $0) }?.object ?? [:]).compactMap { k, v in v.string.flatMap { $0 >= limit ? (k, $0) : nil } }) { a, _ in a }
    }

    /// Those of `items` not told by `name` before; all are noted. Nil on the first look, which tells nothing.
    mutating func fresh(_ name: String, _ items: [AlertItem], known: Bool, today: String) -> [AlertItem]? {
        let first = told["__baseline__:\(name)"] == nil
        // Nothing came back: perhaps the source was out of reach, so this wasn't the first look.
        if first, !known { return nil }
        let new = items.filter { told["\(name):\($0.id)"] == nil }
        for i in new { told["\(name):\(i.id)"] = today }
        if first { told["__baseline__:\(name)"] = today }
        if first || !new.isEmpty { store.set(JSON.object(JSON.Object(told.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })).serialized, for: key) }
        return first ? nil : new
    }
}

/// One look at everything asked for (webhook-engine.ts `runWebhookTick`).
public struct AlertRound: Sendable {
    public var settings: AlertSettings
    public var rules: [AlertRule]
    public var today: String

    public init(settings: AlertSettings, rules: [AlertRule], today: String) { self.settings = settings; self.rules = rules; self.today = today }

    /// A day before or after "2026-12-20", in the same form.
    public static func day(_ date: String, plus n: Int) -> String {
        let p = date.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return date }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        guard let d = c.date(from: DateComponents(year: p[0], month: p[1], day: p[2] + n)) else { return date }
        let o = c.dateComponents([.year, .month, .day], from: d)
        return "\(pad(o.year!, 4))-\(pad(o.month!, 2))-\(pad(o.day!, 2))"
    }

    /// `releases` answers for a calendar, or for what a rule has ticked, nil where it couldn't be
    /// asked; `programs` for what starts soon on the channels a rule means.
    nonisolated(nonsending) public func run(
        _ memory: inout AlertMemory, releases: (CalendarSource, CustomCalendar?) async -> [Release]?, programs: (AlertRule) async -> [AlertItem], send: (AlertWay, AlertMessage) async -> Bool
    ) async -> Int {
        var held: [CalendarSource: [Release]] = [:], sent = 0
        nonisolated(nonsending) func list(_ s: CalendarSource) async -> [Release] {
            if let h = held[s] { return h }
            let found = await releases(s, nil) ?? []
            held[s] = found
            return found
        }
        let last = Self.day(today, plus: 2)
        func soon(_ r: Release) -> Bool { r.date >= today && r.date <= last }

        for source in AlertSettings.sources where settings.sends(source) {
            guard AlertWay.allCases.contains(where: settings.ready) else { return 0 }
            let all = await list(source).filter(settings.takes), items = all.filter(soon).map(AlertItem.init)
            for way in AlertWay.allCases where settings.ready(way) {
                guard let new = memory.fresh("\(source.rawValue):\(way.rawValue)", items, known: !all.isEmpty, today: today), !new.isEmpty else { continue }
                if await send(way, AlertMessage(text: Self.headline(source, new.count), items: new)) { sent += new.count }
            }
        }
        for rule in rules where rule.on {
            let ways = AlertWay.allCases.filter { rule.ways.contains($0) && settings.ready($0) }
            guard let event = rule.event, !ways.isEmpty else { continue }
            var items: [AlertItem], known: Bool
            if event == .liveTvEvent {
                items = await programs(rule)
                known = !items.isEmpty
                // A programme is told as it comes near: there is no backlog to pass over first.
                if known, memory.told["__baseline__:rule:\(rule.id)"] == nil { _ = memory.fresh("rule:\(rule.id)", [], known: true, today: today) }
            } else {
                let all: [Release] = if let own = rule.asks { await releases(.custom, own) ?? [] } else { await list(event.source) }
                known = !all.isEmpty
                var seen = Set<String>()
                items = all.filter { soon($0) && rule.takes($0) && seen.insert($0.id).inserted }.map(AlertItem.init)
            }
            guard let new = memory.fresh("rule:\(rule.id)", items, known: known, today: today), !new.isEmpty else { continue }
            let text = "Harbor rule \"\(rule.name)\": \(new.count) new \(new.count == 1 ? "release" : "releases")"
            for way in ways { if await send(way, AlertMessage(text: text, items: new)) { sent += new.count } }
        }
        return sent
    }

    static func headline(_ s: CalendarSource, _ n: Int) -> String {
        let noun = n == 1 ? "release" : "releases"
        return switch s {
        case .library: "Harbor: \(n) upcoming \(noun) from your library"
        case .trakt: "Harbor: \(n) upcoming \(noun) from your Trakt watchlist"
        case .anticipated: "Harbor: \(n) new entries on Trakt Anticipated"
        case .custom: "Harbor: \(n) new \(noun) in your custom feed"
        default: "Harbor: \(n) new upcoming \(noun)"
        }
    }
}

extension Vault {
    /// A sealed setting that is more than words.
    public func sealedValue(_ syncId: String, _ field: String) -> JSON? { open(syncId, "vault")?["settings"]?.object?[field] }

    public func writeSealedValue(_ syncId: String, _ field: String, _ value: JSON) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            var settings = next["settings"]?.object ?? JSON.Object()
            guard settings[field] != value else { return false }
            settings[field] = value
            next["settings"] = .object(settings)
            return true
        }
    }
}
