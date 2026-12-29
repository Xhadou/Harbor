import Foundation

// The promoters below publish their calendars as web pages only. All reading of pages in Sports
// is in this file; each page is asked for as Harbor, kept half an hour, and never shown.

struct PageError: Error {}

enum EventPages {
    /// `safeFetchBytes(…, 9000, 1_000_000)`
    static func load(_ url: String, _ http: SportsHTTP) async throws -> PageNode {
        let html = try await http.text(url)
        guard html.utf16.count <= 1_000_000 else { throw PageError() }
        return PageNode.read(html)
    }

    private static let space = JSRegex(#"\s+"#)
    static func clean(_ s: String?, _ limit: Int = .max) -> String {
        let t = JS.trim(space.replacingAll(in: s ?? "", with: " "))
        return limit == .max ? t : t.take(limit)
    }

    /// An address of the page's own site, or nil.
    static func own(_ value: String?, _ origin: String) -> WebURL? {
        guard let value, !value.isEmpty, let u = WebURL(value, base: origin), u.origin == origin, !u.text.contains("@") else { return nil }
        return u
    }

    static func game(_ id: String, league: String, source: String, name: String, venue: String, draw: String, startMs: Int) -> SportsGame {
        var g = SportsGame(eventId: id, league: league, state: .pre, startMs: startMs)
        g.source = source
        g.context = SportsContext(id: id, name: name, round: "", draw: draw, venue: venue, major: false)
        return g
    }

    /// Noon of the viewer's day, which only sorts the event.
    static func noon(_ date: String, _ days: SportsDays) -> Int { days.start(of: date.replacingOccurrences(of: "-", with: "")) + 12 * 3_600_000 }
}

/// One answer for whoever asks at the same time, kept for a while.
actor KeptPages {
    static let one = KeptPages(), boxing = KeptPages()
    private var kept: (at: Int, games: [SportsGame], failed: Bool)?
    private var running: Task<(games: [SportsGame], failed: Bool), any Error>?

    func games(_ now: Int, _ read: @escaping @Sendable (_ before: [SportsGame]) async throws -> (games: [SportsGame], failed: Bool)) async throws -> [SportsGame] {
        if let kept, now - kept.at < (kept.failed ? 60_000 : 1_800_000) { return kept.games }
        let before = kept?.games ?? []
        let task = running ?? Task { try await read(before) }
        running = task
        defer { running = nil }
        do {
            let r = try await task.value
            kept = (now, r.games, r.failed)
            return r.games
        } catch {
            guard !before.isEmpty else { throw error }
            kept = (now, before, true)
            return before
        }
    }
}

/// ONE Championship's calendar: exact times, no results (providers/one-schedule.ts).
enum OneSchedule {
    static let page = "https://www.onefc.com/events/"
    private static let stamp = JSRegex(#"^\d{10}$"#), path = JSRegex(#"^/events/[a-z0-9-]+/$"#)

    static func games(_ http: SportsHTTP, _ days: SportsDays, _ kept: KeptPages = .one) async throws -> [SportsGame] {
        try await kept.games(days.now()) { _ in (try parse(await EventPages.load(page, http)), false) }
    }

    static func parse(_ root: PageNode) throws -> [SportsGame] {
        var order: [String] = [], found: [String: SportsGame] = [:]
        for card in root.all(".simple-post-card.is-event").prefix(100) {
            let title = card.first("a.title"), name = JS.trim(title?.text ?? ""), time = card.first("[data-timestamp]")?["data-timestamp"] ?? ""
            guard stamp.test(time), let seconds = Int(time), !name.isEmpty,
                  let url = WebURL(title?["href"] ?? ""), url.origin == "https://www.onefc.com", path.test(url.path) else { continue }
            let id = JS.split(url.path, "/")[2]
            var g = EventPages.game(id, league: "ONE", source: "official-one", name: name, venue: JS.trim(card.first(".location")?.text ?? ""), draw: "", startMs: seconds * 1000)
            if let image = WebURL(card.first("img")?["src"] ?? ""), image.origin == "https://cdn.onefc.com" { g.artwork = image.text }
            if card.isInside("#past-events-section") { g.state = .post }
            if found.updateValue(g, forKey: id) == nil { order.append(id) }
        }
        guard !order.isEmpty else { throw PageError() }
        return order.map { found[$0]! }.stableSorted { $0.startMs < $1.startMs }
    }
}

/// The calendars of three boxing promoters (providers/boxing-schedule.ts, boxing-partners.ts).
enum BoxingSchedule {
    static let matchroom = "https://www.matchroomboxing.com", pbc = "https://www.premierboxingchampions.com", queensberry = "https://queensberry.co.uk"

    static func games(_ http: SportsHTTP, _ days: SportsDays, _ kept: KeptPages = .boxing) async throws -> [SportsGame] {
        try await kept.games(days.now()) { before in
            let load: Load = { try await EventPages.load($0, http) }
            let parts = await inOrder([
                { await matchroomGames(load, days) },
                { await named(load, pbc + "/boxing-schedule", before, { pbcGames($0, days) }, pbcPeople) },
                { await named(load, queensberry + "/pages/events", before, { queensberryGames($0, days) }, queensberryPeople) },
            ] as [@Sendable () async -> Part])
            let games = merge(parts.flatMap(\.games), [], days), failed = parts.contains(where: \.failed)
            if games.isEmpty, failed { throw PageError() }
            // What was known from a calendar that failed stays; one that answered is believed.
            let stays = before.filter { g in zip(["matchroom:", "pbc:", "queensberry:"], parts).contains { g.eventId.hasPrefix($0) && $1.failed } }
            return (merge(games, stays, days), failed)
        }
    }

    typealias Load = @Sendable (String) async throws -> PageNode
    struct Part: Sendable { var games: [SportsGame] = []; var failed = false }

    /// Two at a time, the results in the order asked.
    private static func inOrder<T: Sendable>(_ jobs: [@Sendable () async -> T]) async -> [T] {
        await withTaskGroup(of: (Int, T).self) { group in
            var next = 0, out: [(Int, T)] = []
            func start() { if next < jobs.count { let i = next, job = jobs[i]; next += 1; group.addTask { (i, await job()) } } }
            start(); start()
            while let r = await group.next() { out.append(r); start() }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// A calendar, then the event's own page of the first twelve for who fights and their pictures.
    private static func named(_ load: @escaping Load, _ url: String, _ before: [SportsGame], _ list: (PageNode) -> [SportsGame]?, _ people: @escaping @Sendable (PageNode, SportsGame) -> SportsGame) async -> Part {
        guard let page = try? await load(url), let games = list(page) else { return Part(failed: true) }
        let first = await inOrder(games.prefix(12).map { g in {
            guard let url = address(g) else { return (g, false) }
            if let page = try? await load(url) { return (people(page, g), false) }
            guard let old = before.first(where: { $0.eventId == g.eventId }) else { return (g, true) }
            var g = g
            func keep(_ side: inout SportsSide, _ was: SportsSide) {
                guard side.name.isEmpty || side.name == was.name else { return }
                side.name = was.name
                if side.logo.isEmpty { side.logo = was.logo }
            }
            keep(&g.home, old.home); keep(&g.away, old.away)
            return (g, true)
        } as @Sendable () async -> (SportsGame, Bool) })
        return Part(games: first.map(\.0) + games.dropFirst(12), failed: first.contains(where: \.1))
    }

    private static let shapes: [(String, JSRegex, String)] = [
        ("matchroom:", JSRegex(#"^events/[a-z0-9-]+$"#), matchroom), ("pbc:", JSRegex(#"^fight-night-[a-z0-9-]+$"#), pbc),
        ("queensberry:", JSRegex(#"^(?:blogs|pages)/(?:events/)?[a-z0-9-]+$"#), queensberry),
    ]
    /// `officialBoxingUrl`: the promoter's own page of the event.
    static func address(_ g: SportsGame) -> String? {
        guard g.source == "official-boxing" else { return nil }
        for (prefix, shape, site) in shapes where g.eventId.hasPrefix(prefix) {
            let path = String(g.eventId.dropFirst(prefix.count))
            return shape.test(path) ? "\(site)/\(path)\(site == matchroom ? "/" : "")" : nil
        }
        return nil
    }

    // MARK: Matchroom

    struct Card: Sendable { var url: String, title: String, venue: String, image: String? }
    private static let matchroomEvent = JSRegex(#"^https://www\.matchroomboxing\.com/events/[a-z0-9-]+/$"#)
    private static let unknown = JSRegex(#"^(?:tbc|tba)(?:\s+(?:tbc|tba))*$"#, "i"), unknownVs = JSRegex(#"^(?:TBC|TBA)\s+vs"#, "i"), roman = JSRegex("^[ivx]+$")

    private static func matchroomImage(_ s: String?) -> String? { WebURL(s ?? "").flatMap { $0.origin == matchroom && $0.path.hasPrefix("/app/uploads/") ? $0.text : nil } }

    static func matchroomCards(_ page: PageNode) -> [Card]? {
        page.first(".events-upcoming")?.all(".fight-card").prefix(12).compactMap { card in
            guard let link = card.first("a[href*=/events/]"), let url = link["href"], matchroomEvent.test(url) else { return nil }
            let image = card.first(".image img")
            return Card(url: url, title: EventPages.clean(link["title"], 200), venue: EventPages.clean(card.first(".location")?.text, 200),
                        image: matchroomImage(image?["data-src"]?.nilIfEmpty ?? image?["src"]))
        }
    }

    static func matchroomGame(_ page: PageNode, _ card: Card, _ days: SportsDays) -> SportsGame? {
        guard page.first("link[rel=canonical]")?["href"] == card.url, let hero = page.first(".single-event-hero .event-details"),
              let date = date(inside: hero.first(".date")?.text ?? "") else { return nil }
        let sides = [".boxer-1", ".boxer-2"].map { which -> SportsSide in
            let person = hero.first(which)
            let name = EventPages.clean([person?.first(".first-name")?.text, person?.first(".last-name")?.text].compactMap { $0?.nilIfEmpty }.joined(separator: " "), 200)
            var s = SportsSide(name: unknown.test(name) ? "" : name, logo: matchroomImage(person?.first("img.main")?["src"]) ?? "")
            s.record = (person?.all(".record p") ?? []).map { EventPages.clean($0.text, 200) }.joined(separator: " · ").nilIfEmpty
            return s
        }
        let slug = String(card.url.dropFirst(matchroom.count + 1).dropLast())
        let name = sides.allSatisfy { !$0.name.isEmpty } ? "\(sides[0].name) vs \(sides[1].name)"
            : unknownVs.test(card.title) ? JS.split(JS.split(slug, "/").last!, "-").map { roman.test($0) ? $0.uppercased() : $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            : card.title
        var g = EventPages.game("matchroom:\(slug)", league: "BOXING", source: "official-boxing", name: name, venue: card.venue, draw: "Matchroom Boxing", startMs: EventPages.noon(date, days))
        g.dateOnly = date
        g.home = sides[0]; g.away = sides[1]
        g.artwork = card.image
        g.broadcasts = page.first("a[href*=dazn.com]") == nil ? [] : ["DAZN"]
        return g
    }

    private static func matchroomGames(_ load: @escaping Load, _ days: SportsDays) async -> Part {
        guard let page = try? await load(matchroom + "/events/"), let cards = matchroomCards(page) else { return Part(failed: true) }
        let games = await inOrder(cards.map { card in { (try? await load(card.url)).flatMap { matchroomGame($0, card, days) } } as @Sendable () async -> SportsGame? })
        return Part(games: games.compactMap { $0 }, failed: games.contains { $0 == nil })
    }

    // MARK: Premier Boxing Champions

    private static let pageTitle = JSRegex(#"^[A-Za-z]+,\s+[A-Za-z]+\s+\d{1,2},?\s+\d{4}"#), plainPath = JSRegex("^/[a-z0-9/-]+$", "i")

    private static func eventPath(_ href: String?, _ site: String, _ prefix: String) -> String? {
        EventPages.own(href, site).flatMap { $0.path.hasPrefix(prefix) && plainPath.test($0.path) ? $0.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) : nil }
    }

    static func pbcGames(_ page: PageNode, _ days: SportsDays) -> [SportsGame]? {
        let cards = page.all(".fight-row").prefix(30)
        guard !cards.isEmpty else { return nil }
        return sorted(cards.compactMap { card in
            let heading = card.first(".schedule-date"), text = EventPages.clean(heading?.text), h = JSHaystack(text)
            let people = (card.first("h2 a")?.all("span") ?? []).map { EventPages.clean($0.text) }
            guard let path = eventPath(card.first("a[href*=fight-night-]")?["href"], pbc, "/fight-night-"),
                  let shown = pageTitle.firstMatch(h).map({ h.string($0.range(0)!) }), let date = calendarDate(shown),
                  people.count == 2, people.allSatisfy({ !$0.isEmpty && $0.length <= 120 }) else { return nil }
            let at = eastern(date, EventPages.clean(heading?.first(".time")?.text))
            var g = EventPages.game("pbc:\(path)", league: "BOXING", source: "official-boxing", name: people.joined(separator: " vs "),
                                    venue: EventPages.clean(card.first(".arena")?.text), draw: "Premier Boxing Champions", startMs: at ?? EventPages.noon(date, days))
            if at == nil { g.dateOnly = date }
            g.home = SportsSide(name: people[0]); g.away = SportsSide(name: people[1])
            return g
        })
    }

    private static let portrait = JSRegex(#"^/sites/default/files/(?:styles/fight_315x315/public/)?BioImage_[a-z0-9_.-]+\.(?:jpe?g|png|webp)$"#, "i"), pbcId = JSRegex(#"^pbc:fight-night-[a-z]+-\d{1,2}-\d{4}$"#)
    private static func plain(_ s: String) -> String { EventPages.clean(s.precomposedStringWithCompatibilityMapping).lowercased() }

    /// `parsePbcDetail`: a picture is a fighter's only when the page says so by name.
    static func pbcPeople(_ page: PageNode, _ game: SportsGame) -> SportsGame {
        let own = page.all("link[rel=canonical]"), ending = " fighter profile"
        guard pbcId.test(game.eventId), own.count == 1, own[0]["href"] == "\(pbc)/\(game.eventId.dropFirst(4))" else { return game }
        var found: [String: Set<String>] = [:]
        for image in page.all(".fight-image img").prefix(60) {
            let alt = plain(image["alt"] ?? "")
            guard alt.hasSuffix(ending), let name = String(alt.dropLast(ending.count)).nilIfEmpty, let url = EventPages.own(image["src"], pbc), !url.text.contains("#"), portrait.test(url.path) else { continue }
            found[name, default: []].insert(url.text)
        }
        var g = game
        func fill(_ s: inout SportsSide) { if let all = found[plain(s.name)], all.count == 1 { s.logo = all.first! } }
        fill(&g.home); fill(&g.away)
        return g
    }

    // MARK: Queensberry

    private static let poster = JSRegex(#"\.(?:png|jpe?g|webp)$"#, "i"), shopImage = JSRegex(#"^/cdn/shop/files/[^/]+\.(?:png|jpe?g|webp)$"#, "i"), dashes = JSRegex("^-+|-+$", "g"), rematch = JSRegex(#"\s+[2-9]$"#)

    static func queensberryGames(_ page: PageNode, _ days: SportsDays) -> [SportsGame]? {
        let cards = page.all(".upcoming-events-blocks").prefix(30)
        guard !cards.isEmpty else { return nil }
        return sorted(cards.compactMap { card in
            let title = EventPages.clean(card.first("h3")?.text)
            guard let path = eventPath(card.first(".upcoming-first-btn a")?["href"], queensberry, "/pages/"),
                  let date = calendarDate(card.first(".upcoming-first-icon-text")?.text ?? ""), !title.isEmpty, title.length <= 250 else { return nil }
            var g = EventPages.game("queensberry:\(path)", league: "BOXING", source: "official-boxing", name: title,
                                    venue: EventPages.clean(card.first(".upcoming-second-icon-text")?.text), draw: "Queensberry", startMs: EventPages.noon(date, days))
            g.dateOnly = date
            if let image = EventPages.own(card.first("img")?["src"], queensberry), image.path.hasPrefix("/cdn/shop/files/"), poster.test(image.path) { g.poster = image.text; g.artwork = image.text }
            return g
        })
    }

    private static func fighter(_ heading: PageNode?) -> String {
        let label = EventPages.clean(heading?.first("span")?.text), name = EventPages.clean(heading?.text)
        return !label.isEmpty && name.hasPrefix(label) ? EventPages.clean(String(name.dropFirst(label.count))) : name
    }

    /// `parseQueensberryDetail`: the two of the main event, when the page names both.
    static func queensberryPeople(_ page: PageNode, _ game: SportsGame) -> SportsGame {
        guard page.first("link[rel=canonical]")?["href"] == "\(queensberry)/\(game.eventId.dropFirst("queensberry:".count))" else { return game }
        let banners = page.all(".custom-banner-content h2").prefix(3)
        guard banners.count == 2 else { return game }
        let announced = banners.map { rematch.replacingAll(in: SportsText.search("\(dashes.replacingAll(in: EventPages.clean($0.first("span")?.text), with: "")) \(fighter($0))"), with: "") }
        guard announced.allSatisfy({ JS.split($0, " ").count > 1 }), announced[0] != announced[1] else { return game }
        let people = page.all("#id-fighter-result .fighter-result-info-image-content").prefix(4).map { panel in
            (name: fighter(panel.first("h3")), image: EventPages.own(panel.first("img")?["src"], queensberry).flatMap { shopImage.test($0.path) && !$0.text.contains("#") ? $0.text : nil })
        }.filter { $0.name.length <= 120 && JS.split($0.name, " ").count > 1 }
        var g = game
        for (i, name) in announced.enumerated() {
            let same = people.filter { SportsText.search($0.name) == name }, was = i == 0 ? game.home : game.away
            guard same.count == 1, was.name.isEmpty || SportsText.search(was.name) == name else { return game }
            var s = was
            s.name = same[0].name
            if let image = same[0].image { s.logo = image }
            if i == 0 { g.home = s } else { g.away = s }
        }
        return g
    }

    // MARK: Dates

    private static let long = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let within = JSRegex(#"\b(\d{1,2})\s+(January|February|March|April|May|June|July|August|September|October|November|December)\s+(20\d{2})\b"#, "i")
    private static let dayFirst = JSRegex(#"^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$"#), monthFirst = JSRegex(#"^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})$"#), weekday = JSRegex(#"^[A-Za-z]+,\s*"#)
    private static let clock = JSRegex(#"^(\d{1,2})(?::(\d{2}))?\s*(AM|PM)\s+ET\b"#, "i")

    private static func iso(_ y: Int, _ m: Int, _ d: Int) -> String? {
        let c = ISODate.civil(fromDays: ISODate.days(year: y, month: m, day: d))
        return c.month == m && c.day == d ? String(format: "%04d-%02d-%02d", y, m, d) : nil
    }

    /// `publishedBoxingDate`
    static func date(inside text: String) -> String? {
        let h = JSHaystack(text)
        guard let m = within.firstMatch(h), let month = long.firstIndex(of: h.string(m.range(2)!).lowercased()) else { return nil }
        return iso(Int(h.string(m.range(3)!))!, month + 1, Int(h.string(m.range(1)!))!)
    }

    /// `boxingCalendarDate`
    static func calendarDate(_ value: String) -> String? {
        let h = JSHaystack(weekday.replacingAll(in: EventPages.clean(value), with: ""))
        let first = dayFirst.firstMatch(h)
        guard let m = first ?? monthFirst.firstMatch(h) else { return nil }
        let word = h.string(m.range(first != nil ? 2 : 1)!).lowercased().prefix(3)
        guard let day = Int(h.string(m.range(first != nil ? 1 : 2)!)), let month = long.firstIndex(where: { $0.hasPrefix(word) }), word.count == 3,
              let year = Int(h.string(m.range(3)!)), (2020...2100).contains(year) else { return nil }
        return iso(year, month + 1, day)
    }

    /// `boxingEasternTime`: the time shown is New York's.
    static func eastern(_ date: String, _ time: String) -> Int? {
        let h = JSHaystack(time), p = date.split(separator: "-").compactMap { Int($0) }
        guard let m = clock.firstMatch(h), p.count == 3, let hour = Int(h.string(m.range(1)!)), (1...12).contains(hour) else { return nil }
        let minute = m.range(2).flatMap { Int(h.string($0)) } ?? 0
        guard minute <= 59, let zone = TimeZone(identifier: "America/New_York") else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let wall = DateComponents(year: p[0], month: p[1], day: p[2], hour: hour % 12 + (h.string(m.range(3)!).uppercased() == "PM" ? 12 : 0), minute: minute)
        guard let at = c.date(from: wall), c.dateComponents([.hour, .minute], from: at) == DateComponents(hour: wall.hour, minute: wall.minute) else { return nil }
        return Int(at.timeIntervalSince1970) * 1000
    }

    // MARK: One list

    private static func sorted(_ games: [SportsGame]) -> [SportsGame] {
        var order: [String] = [], by: [String: SportsGame] = [:]
        for g in games where by.updateValue(g, forKey: g.eventId) == nil { order.append(g.eventId) }
        return order.map { by[$0]! }.stableSorted { $0.startMs < $1.startMs }
    }

    private static let versus = JSRegex(#"\s+(?:vs\.?|v\.?|versus)\s+"#, "gi")
    private static func names(_ g: SportsGame) -> [String] {
        let all = g.hasTwoSides ? [g.home.name, g.away.name] : JS.split(versus.replacingAll(in: g.context?.name.nilIfEmpty ?? g.home.name, with: "\u{1}"), "\u{1}")
        return all.count == 2 ? all.map(SportsText.search).sorted { Array($0.utf16).lexicographicallyPrecedes(Array($1.utf16)) } : []
    }

    /// `mergeBoxingGames`: one fight in two calendars is one card; a rematch on another date stays.
    static func merge(_ official: [SportsGame], _ more: [SportsGame], _ days: SportsDays) -> [SportsGame] {
        var out: [SportsGame] = []
        for g in official + more where !out.contains(where: { $0.source == g.source && $0.eventId == g.eventId }) {
            let mine = names(g)
            let same = mine.isEmpty ? nil : out.firstIndex { o in
                guard abs(o.startMs - g.startMs) <= 36 * 3_600_000 else { return false }
                let other = names(o)
                return !other.isEmpty && zip(mine, other).allSatisfy { a, b in a == b || (!a.contains(" ") && b.hasSuffix(" \(a)")) || (!b.contains(" ") && a.hasSuffix(" \(b)")) }
            }
            guard let same else { out.append(g); continue }
            if out[same].artwork?.nilIfEmpty == nil { out[same].artwork = g.artwork }
            if out[same].poster?.nilIfEmpty == nil { out[same].poster = g.poster }
        }
        return out.stableSorted { $0.startMs < $1.startMs }
    }

    /// `boxingOnDay`
    static func isOn(_ g: SportsGame, _ day: String, upcoming: Bool, _ days: SportsDays) -> Bool {
        let own = g.dateOnly?.replacingOccurrences(of: "-", with: "") ?? days.stamp(g.startMs)
        return upcoming ? g.state != .post && own >= day : own == day
    }
}

extension SportsGame {
    /// The organiser's own page of the event, where its calendar is what we read.
    public var officialPage: String? {
        if source == "official-boxing" { return BoxingSchedule.address(self) }
        if league == "ONE", source == "official-one", eventId.wholeMatch(of: /[a-z0-9-]+/) != nil { return "https://www.onefc.com/events/\(eventId)/" }
        return nil
    }
}

/// A driver's page at nascar.com: only the career table on it, which no feed has.
enum NascarPage {
    private static let canonical = JSRegex(#"<link\b[^>]*\brel=["']canonical["'][^>]*>"#, "i"), href = JSRegex(#"\bhref=["']([^"']+)["']"#, "i"),
                               row = JSRegex(#"<div\b[^>]*class=["']table-row["'][^>]*>"#, "gi"), cell = JSRegex(#"<div\b[^>]*class=["']([^"']*\brow-col\b[^"']*)["'][^>]*>([\s\S]*?)<\/div>"#, "gi"),
                               tag = JSRegex("<[^>]*>", "g"), seriesOf = JSRegex("seriesId-([123])"), tail = JSRegex(#"\/$"#), blank = JSRegex(#"\s+"#, "g")

    private static func group(_ r: JSRegex, _ s: String, _ n: Int) -> String? {
        let h = JSHaystack(s)
        return r.firstMatch(h)?.range(n).map(h.string)
    }

    static func career(_ html: String, at address: String, thisYear: Int) -> [Nascar.CareerSeason] {
        func path(_ s: String?) -> String? { s.flatMap { WebURL($0) }.map { tail.replacingAll(in: $0.path, with: "") } }
        guard let link = group(canonical, html, 0), let own = Nascar.official(group(href, link, 1)), path(own) == path(address), let at = html.range(of: "aria-label=\"All-Time Career Table\"") else { return [] }
        var kept: [String: Nascar.CareerSeason] = [:]
        for r in JS.split(row.replacingAll(in: String(html[at.lowerBound...].prefix(300_000)), with: "\u{1}"), "\u{1}").dropFirst().prefix(199) {
            let h = JSHaystack(r), cells = cell.allMatches(h).map { (name: $0.range(1).map(h.string) ?? "", value: $0.range(2).map(h.string) ?? "") }
            func value(_ name: String) -> Double? {
                cells.first { JS.split(blank.replacingAll(in: $0.name, with: " "), " ").contains(name) }.flatMap { Nascar.number(.string(JS.trim(tag.replacingAll(in: $0.value, with: "")))) }
            }
            guard let y = value("year").map({ Int($0) }), y >= 1949, y <= thisYear + 1, let s = cells.lazy.compactMap({ group(seriesOf, $0.name, 1) }).first.flatMap({ Int($0) }).flatMap(Nascar.Series.init(rawValue:)) else { continue }
            kept["\(y):\(s.rawValue)"] = .init(season: y, series: s, figures: .init(starts: value("starts"), wins: value("wins"), poles: value("poles"), top5: value("top-5s"), top10: value("top-10s"), lapsLed: value("laps-led")))
        }
        return kept.values.sorted { $0.season != $1.season ? $0.season > $1.season : $0.series.rawValue < $1.series.rawValue }
    }
}

/// Two leagues publish their schedule only inside their own pages, as data the page is drawn from.
enum EsportsPages {
    private static let tooLong = 8_000_000

    /// `extractRiotEvents`: the matches lolesports.com and valorantesports.com carry in the page.
    static func riot(_ html: String, _ title: Esports.Title, now: Int) throws -> [Esports.Match] {
        guard html.utf8.count <= tooLong else { throw PageError() }
        let bytes = Array(html.utf8), marker = Array(#"{"__typename":"EventMatch""#.utf8)
        var rows: [JSON] = [], from = 0
        while rows.count < 500, let start = find(marker, in: bytes, from: from) {
            var depth = 0, quoted = false, escaped = false, end = start
            scan: while end < min(bytes.count, start + 250_000) {
                let c = bytes[end]
                if quoted {
                    if escaped { escaped = false } else if c == UInt8(ascii: "\\") { escaped = true } else if c == UInt8(ascii: "\"") { quoted = false }
                } else if c == UInt8(ascii: "\"") { quoted = true } else if c == UInt8(ascii: "{") { depth += 1 } else if c == UInt8(ascii: "}") {
                    depth -= 1
                    if depth == 0 { break scan }
                }
                end += 1
            }
            from = end + 1
            if end < bytes.count, let j = try? JSON(parsing: String(decoding: bytes[start...end], as: UTF8.self)) { rows.append(j) }
        }
        // A page that changed says that it can't be read, not that nothing is on.
        guard !rows.isEmpty else { throw PageError() }
        let origin = title == .lol ? "https://lolesports.com" : "https://valorantesports.com"
        return Esports.current(rows.compactMap { r in
            let id = Esports.text(r["id"])
            guard let state: SportsGame.State = ["unstarted": .pre, "inProgress": .live, "completed": .post][Esports.text(r["state"])], Esports.digits.test(id), let start = Esports.date(r["startTime"]) else { return nil }
            let teams = (r["matchTeams"]?.array ?? []).prefix(2).map { t in
                Esports.Team(id: JS.split(Esports.text(t["id"]), ":").last ?? "", name: Esports.text(t["name"]), code: Esports.text(t["code"]).nilIfEmpty, logo: Esports.image(t["image"]),
                             score: state == .pre ? nil : Esports.whole(t["result"]?["gameWins"]), winner: t["result"]?["outcome"]?.string == "win")
            }
            guard teams.count == 2 else { return nil }
            let cup = r["tournament"], cupId = Esports.text(cup?["id"]), strategy = r["match"]?["strategy"]
            let streams = (r["streams"]?.array ?? []).compactMap { s -> Esports.Stream? in
                let platform = JS.lowercased(Esports.text(s["provider"])), own = Esports.text(s["parameter"]), name = Esports.text(s["name"]).nilIfEmpty ?? Esports.text(s["locale"]).nilIfEmpty ?? platform
                let found = Esports.Stream(title: name, url: platform == "twitch" ? "https://www.twitch.tv/\(own)" : "https://www.youtube.com/watch?v=\(own)", platform: platform)
                return Esports.isAllowed(found) ? found : nil
            }
            return Esports.Match(matchId: id, title: title, state: state, startMs: start,
                                 event: .init(id: cupId.nilIfEmpty ?? Esports.text(r["league"]?["id"]), name: [Esports.text(r["league"]?["name"]), Esports.text(cup?["name"])].filter { !$0.isEmpty }.joined(separator: " · "), logo: Esports.image(r["league"]?["image"]), stage: Esports.text(r["blockName"])),
                                 teams: Array(teams), bestOf: strategy?["type"]?.string == "bestOf" ? Esports.whole(strategy?["count"]) : nil, streams: streams,
                                 page: Esports.digits.test(cupId) ? "\(origin)/en-US/tournament/\(cupId)" : "\(origin)/en-US/schedule")
        }, now: now)
    }
    private static func find(_ needle: [UInt8], in hay: [UInt8], from: Int) -> Int? {
        guard hay.count >= needle.count, from <= hay.count - needle.count else { return nil }
        return hay.withUnsafeBytes { h in
            needle.withUnsafeBytes { n in
                memmem(h.baseAddress! + from, h.count - from, n.baseAddress!, n.count).map { UnsafeRawPointer($0) - h.baseAddress! }
            }
        }
    }

    private static let chunk = JSRegex(#"streamController\.enqueue\(("(?:\\.|[^"\\])*")\)"#, "g"), name = JSRegex(#"^_\d+$"#), key = JSRegex("^[a-z0-9-]+$"), uuid = JSRegex("^[a-f0-9-]{36}$"), best = JSRegex("^BO[1-9]$")

    /// `parseBlastRocketLeague`: blast.tv carries a table whose rows point at each other by number.
    static func blast(_ html: String, now: Int) throws -> [Esports.Match] {
        guard html.utf8.count <= tooLong else { throw PageError() }
        var cups: [JSON] = []
        let h = JSHaystack(html)
        for m in chunk.allMatches(h) {
            guard let quoted = m.range(1).map(h.string), let inner = (try? JSON(parsing: quoted))?.string, let table = (try? JSON(parsing: inner))?.array, table.count <= 30_000 else { continue }
            func label(_ k: String) -> String { name.test(k) ? Int(k.dropFirst()).flatMap { $0 < table.count ? table[$0].string : nil } ?? "" : "" }
            var reads = 0
            func value(_ ref: JSON, _ depth: Int) -> JSON {
                reads += 1
                guard depth <= 12, reads <= 30_000, let i = ref.int, table.indices.contains(i) else { return .null }
                switch table[i] {
                case .array(let a): return .array(a.map { value($0, depth + 1) })
                case .object(let o):
                    var out = JSON.Object()
                    for (k, v) in o { let n = label(k); if !n.isEmpty { out[n] = value(v, depth + 1) } }
                    return .object(out)
                default: return table[i]
                }
            }
            for (i, row) in table.enumerated() {
                guard let o = row.object, o.contains(where: { label($0.key) == "matches" }) else { continue }
                reads = 0
                cups.append(value(.number(String(i)), 0))
            }
        }
        guard !cups.isEmpty else { throw PageError() }
        return Esports.current(cups.flatMap { cup -> [Esports.Match] in
            let id = Esports.text(cup["id"]), title = Esports.text(cup["name"])
            guard key.test(id), !title.isEmpty else { return [] }
            return (cup["matches"]?.array ?? []).compactMap { r in
                let own = Esports.text(r["id"]), done = r["hasFinished"]?.bool == true, began = JS.truthy(r["startedAt"])
                guard uuid.test(own), let start = Esports.date(began ? r["startedAt"] : r["scheduledAt"]) else { return nil }
                let teams = [("teamA", "teamAScore"), ("teamB", "teamBScore")].map { side, score in
                    let t = r[side], i = Esports.text(t?["id"])
                    return Esports.Team(id: i, name: Esports.text(t?["name"]), code: Esports.text(t?["shortName"]).nilIfEmpty, logo: uuid.test(i) ? "https://assets.blast.tv/images/teams/\(i)?width=128&format=auto" : nil, score: done || began ? Esports.whole(r[score]) : nil)
                }
                let kind = Esports.text(r["type"])
                return Esports.Match(matchId: own, title: .rocketleague, state: done ? .post : began ? .live : .pre, startMs: start,
                                     event: .init(id: id, name: title, logo: "https://assets.blast.tv/images/tournament/\(id)?width=128&format=auto", stage: [Esports.text(r["stageName"]), Esports.text(r["name"])].filter { !$0.isEmpty }.joined(separator: " · ")),
                                     teams: teams, bestOf: best.test(kind) ? Int(kind.dropFirst(2)) : nil, streams: Esports.channelStream(Esports.text(r["metadata"]?["externalStreamUrl"]), "Official broadcast").map { [$0] } ?? [],
                                     page: "https://blast.tv/rl/tournaments/\(id)/series/\(own.prefix(8))/\(teams.map { $0.code ?? "" }.joined(separator: "-"))")
            }
        }, now: now)
    }
}
