import Foundation

/// Which of the viewer's own channels are likely to show an event (iptv-match.ts).
public struct ChannelMatch: Hashable, Sendable, Identifiable {
    public enum Tier: String, Sendable { case exact, likely, possible }
    public struct Reason: Hashable, Sendable {
        public enum Kind: String, Sendable { case attached, team, league, listing, network, region, event }
        public var kind: Kind
        public var label: String
    }
    public var channel: LiveChannel
    public var label: String
    public var score: Int
    public var confidence: Double
    public var tier: Tier
    public var attached: Bool
    public var reasons: [Reason]
    public var id: String { channel.id }

    fileprivate var specificity: Int {
        let events = reasons.filter { $0.kind == .event }.map(\.label)
        return events.contains("TV guide matchup") ? 3 : events.contains("Event matchup") ? 2 : events.isEmpty ? 0 : 1
    }
    static func before(_ a: ChannelMatch, _ b: ChannelMatch) -> Bool {
        if a.attached != b.attached { return a.attached }
        if a.specificity != b.specificity { return a.specificity > b.specificity }
        if a.score != b.score { return a.score > b.score }
        return JS.localeBefore(a.label, b.label)
    }
}

/// A channel with everything a match looks at worked out once.
public struct PreparedChannel: Sendable {
    public var channel: LiveChannel
    public var label: String
    var norm: String, pad: String, compact: String, brand: String
    var tokens: Set<String>
    var groupPad: String
    var region: String?
    var regionLabel: String
    var networks: [String]
    var number: Int?
}

public struct SportsChannels: Sendable {
    public var channels: [PreparedChannel] = []
    public var scanned = 0
    public init() {}

    private let names = ChannelNames.shared

    public init(_ all: [LiveChannel]) {
        scanned = all.count
        let names = ChannelNames.shared
        channels = all.sideBySide { names.prepare($0) }.compactMap { $0 }
    }

    public func search(_ query: String, limit: Int = 40) -> [PreparedChannel] {
        let q = names.normal(query)
        if q.isEmpty { return Array(channels.prefix(limit)) }
        let compact = q.replacingOccurrences(of: " ", with: "")
        return Array(channels.lazy.filter { $0.norm.contains(q) || $0.compact.contains(compact) }.prefix(limit))
    }

    public func matches(_ game: SportsGame, attached: Set<String> = [], broadcasts: [String]? = nil, limit: Int = 8,
                        guide: @escaping @Sendable (String) -> [Programme] = { _ in [] }) -> [ChannelMatch] {
        let data = SportsData.current, league = names.league(game.league), keywords = names.keywords(game.league)
        let leagueLabel = league?.labelEn ?? game.league, leagueRegion = names.region(of: league), group = league?.group ?? ""
        let teams = [names.team(game.home), names.team(game.away)], listings = names.listings(broadcasts ?? game.broadcasts ?? [])
        let judge = EventMatch(game)
        let out = channels.sideBySide { p -> ChannelMatch? in
            let own = attached.contains(p.channel.id)
            let shown = guide(p.channel.id).first { g in
                guard g.startMs <= game.startMs + 1_800_000, g.endMs > game.startMs else { return false }
                let e = judge.evidence(g.title)
                return !e.conflict && (e.both || e.numberMatch)
            }
            let event = judge.evidence(shown?.title ?? p.channel.name)
            if event.conflict, !own { return nil }
            var reasons: [ChannelMatch.Reason] = []
            var score = names.score(teams, p, &reasons) + event.score
            if event.both || event.numberMatch {
                reasons.append(.init(kind: .event, label: shown != nil ? "TV guide matchup" : event.both ? "Event matchup" : "Event number"))
            }
            for word in keywords {
                if p.pad.contains(" \(word) ") { score += 34 } else if p.groupPad.contains(" \(word) ") { score += 12 } else { continue }
                reasons.append(.init(kind: .league, label: leagueLabel))
                break
            }
            score += names.networkScore(p, tag: game.league, group: group, region: leagueRegion, data, &reasons)
            score += names.listingScore(p, listings, &reasons)
            let fit = names.strength(p.region, leagueRegion)
            if fit > 0 {
                score += fit * 5
                if !p.regionLabel.isEmpty { reasons.append(.init(kind: .region, label: p.regionLabel)) }
            }
            if !own, score < 20 { return nil }
            let sure = own ? 1 : max(0, min(1, Double(score) / 92))
            let tier: ChannelMatch.Tier = own || event.both || event.numberMatch ? .exact : min(sure, 0.84) >= 0.5 ? .likely : .possible
            return ChannelMatch(channel: p.channel, label: p.label, score: score, confidence: JS.round(sure * 100) / 100, tier: tier, attached: own,
                                reasons: own ? [.init(kind: .attached, label: leagueLabel)] + reasons : reasons)
        }.compactMap { $0 }
        return Array(out.stableSorted(by: ChannelMatch.before).prefix(limit))
    }
}

/// How channels, teams and networks are named (iptv-networks.ts), with the patterns read once.
final class ChannelNames: Sendable {
    static let shared = ChannelNames(SportsData.current)

    struct Team { var name: String, phrase: String, words: [String], abbr: String? }
    struct Listing { var norm: String, brand: String, number: Int? }

    private let data: SportsData
    private let networks: [(id: String, re: JSRegex)]
    private let byId: [String: SportsData.Network]
    private let patterns: [String: JSRegex]
    private let deglue = JSRegex(#"\b([\p{L}]{3,})(\d{1,2})\b"#, "gu")
    private let other = JSRegex(#"[^\p{L}\p{N}]+"#, "gu")
    private let marks = JSRegex(#"[\u0300-\u036f]"#, "g")
    private let spaces = JSRegex(#"\s+"#, "g")
    private let digitRun = JSRegex(#"\d+"#, "g")
    private let shortNumber = JSRegex(#"^\d{1,2}$"#)
    private let glued = JSRegex(#"^[\p{L}]{2,}(\d{1,2})$"#, "u")
    private let versus = JSRegex(#"\b(?:vs?\.?|versus)\s"#, "i")

    init(_ data: SportsData) {
        self.data = data
        networks = data.networks.map { ($0.id, JSRegex($0.re[0], $0.re.count > 1 ? $0.re[1] : "")) }
        byId = Dictionary(data.networks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        patterns = data.channels.patterns.mapValues { JSRegex($0[0], $0[1]) }
    }

    private func test(_ name: String, _ s: String) -> Bool { patterns[name]?.test(s) ?? false }
    private func replacing(_ name: String, in s: String) -> String { patterns[name]?.replacingAll(in: s, with: " ") ?? s }

    /// `stripPrefix`: "UK: ", "[FR]" and flags say where a channel is from.
    private func strip(_ name: String) -> (region: String?, rest: String) {
        var rest = JS.trim(name), region: String?
        let whole = JSHaystack(name)
        if let m = patterns["FLAG_RE"]?.firstMatch(whole) {
            region = ChannelCountry.of(group: whole.string(m.start..<m.end))?.code
            rest = JS.trim(whole.string(m.end..<whole.units.count))
        }
        for _ in 0..<2 {
            let h = JSHaystack(rest)
            guard let m = patterns["BRACKET_PREFIX"]?.firstMatch(h) ?? patterns["SEP_PREFIX"]?.firstMatch(h), let tag = m.range(1).map(h.string) else { break }
            let country = ChannelCountry.of(group: tag)
            if country == nil, !data.channels.neutralPrefix.contains(JS.lowercased(tag)) { break }
            let next = JS.trim(h.string(m.end..<h.units.count))
            if next.isEmpty { break }
            if let country { region = region ?? country.code }
            rest = next
        }
        return (region, rest)
    }

    /// `normalizeChannelName`
    func normal(_ name: String) -> String {
        let rest = strip(name).rest
        var s = ArabicText.has(rest) ? ArabicText.normalized(rest) : rest
        s = marks.replacingAll(in: JS.normalizedNFKD(JS.lowercased(s)), with: "")
        s = other.replacingAll(in: s, with: " ")
        s = deglue.replacing(in: s) { h, m in h.string(m.range(1)!) + " " + h.string(m.range(2)!) }
        return JS.trim(spaces.replacingAll(in: replacing("QUALITY_RE", in: s), with: " "))
    }

    /// `channelChipLabel`
    func label(_ name: String) -> String {
        let cleaned = JS.trim(spaces.replacingAll(in: replacing("LABEL_SEP_RE", in: replacing("RAW_QUALITY_RE", in: strip(name).rest)), with: " "))
        let out = cleaned.nilIfEmpty ?? JS.trim(name)
        guard out.length > 24 else { return out }
        let cut = Array(out.utf16.prefix(24))
        let space = cut.lastIndex(of: 0x20) ?? -1
        var kept = space >= 12 ? Array(cut[..<space]) : cut
        while let l = kept.last, JS.isWhiteSpace(l) { kept.removeLast() }
        return String(decoding: kept, as: UTF16.self) + "…"
    }

    private func number(_ norm: String) -> Int? {
        for part in norm.split(on: " ").reversed() {
            if shortNumber.test(part) { return Int(part) }
            let h = JSHaystack(part)
            if let m = glued.firstMatch(h) { return Int(h.string(m.range(1)!)) }
        }
        return nil
    }

    func prepare(_ c: LiveChannel) -> PreparedChannel? {
        guard !c.url.isEmpty, !c.name.isEmpty else { return nil }
        let norm = normal(c.name)
        guard norm.length >= 2, !test("JUNK_RE", norm) else { return nil }
        let raw = c.group ?? ""
        let groupPad = " " + (ArabicText.has(raw) ? ArabicText.normalized(raw) : JS.lowercased(raw)) + " "
        let nets = networks.filter { $0.re.test(norm) }.map(\.id)
        guard !nets.isEmpty || test("SPORTY_RE", norm) || test("SPORTY_RE", groupPad) || test("SPORTY_RE", JS.lowercased(c.name)) || versus.test(c.name) else { return nil }
        let (region, rest) = strip(c.name)
        let compact = other.replacingAll(in: norm, with: "")
        let country = ChannelCountry.of(c)
        return PreparedChannel(channel: c, label: label(rest.isEmpty ? c.name : rest), norm: norm, pad: " \(norm) ", compact: compact, brand: digitRun.replacingAll(in: compact, with: ""),
                               tokens: Set(norm.split(on: " ").filter { !$0.isEmpty }), groupPad: groupPad, region: country?.code ?? region,
                               regionLabel: country?.name ?? region ?? "", networks: nets, number: number(norm))
    }

    func league(_ tag: String) -> SportsLeague? { data.espnLeagues.first { $0.tag == tag } }

    func keywords(_ tag: String) -> [String] {
        let l = league(tag)
        var seen = Set<String>()
        return ([l?.labelEn, l?.label, l?.key, tag].compactMap { $0 } + JS.split(data.channels.leagueNames[tag] ?? "", "|")).map(normal)
            .filter { ($0.length >= 3 || $0.unicodeScalars.contains { $0.value >= 0x30 && $0.value <= 0x39 }) && seen.insert($0).inserted }
    }

    func region(of league: SportsLeague?) -> String? {
        guard let league else { return nil }
        let parts = JS.split(league.path, "/"), seg = parts.count > 1 ? parts[1] : ""
        return data.channels.pathRegion[JS.split(seg, ".")[0]] ?? data.channels.pathRegion[seg]
    }

    func strength(_ a: String?, _ b: String?) -> Int {
        guard let a, let b, !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b { return 2 }
        let ba = data.channels.bloc[a] ?? a, bb = data.channels.bloc[b] ?? b
        return ba == b || a == bb || ba == bb ? 1 : 0
    }

    func team(_ s: SportsSide) -> Team {
        let phrase = normal(s.name)
        return Team(name: s.name.nilIfEmpty ?? s.abbr, phrase: phrase, words: phrase.split(on: " ").filter { $0.length >= 4 && !data.channels.teamStop.contains($0) },
                    abbr: s.abbr.length >= 3 ? JS.lowercased(s.abbr) : nil)
    }

    func listings(_ names: [String]) -> [Listing] {
        names.map(normal).filter { $0.length >= 2 }.map {
            Listing(norm: $0, brand: digitRun.replacingAll(in: other.replacingAll(in: $0, with: ""), with: ""), number: number($0))
        }
    }

    func score(_ teams: [Team], _ p: PreparedChannel, _ reasons: inout [ChannelMatch.Reason]) -> Int {
        var hits = 0, weak = 0
        for t in teams {
            let found = t.words.filter { p.tokens.contains($0) }
            if (t.phrase.length >= 4 && p.pad.contains(" \(t.phrase) ")) || found.count >= 2 || (found.count == 1 && found[0].length >= 5 && !data.channels.commonTeamWords.contains(found[0])) {
                hits += 1
                reasons.append(.init(kind: .team, label: t.name))
            } else if let a = t.abbr, p.tokens.contains(a) { weak += 1 }
        }
        return hits >= 2 ? 60 : hits == 1 ? 26 : weak >= 2 ? 16 : 0
    }

    func networkScore(_ p: PreparedChannel, tag: String, group: String, region: String?, _ data: SportsData, _ reasons: inout [ChannelMatch.Reason]) -> Int {
        var best = 0, base = 0, label = ""
        for n in p.networks.compactMap({ byId[$0] }) {
            let own = n.leagues.contains(tag) ? 30 : !group.isEmpty && n.groups.contains(group) ? 14 : 6
            let total = own + strength(n.region, region) * 6
            if total > best { best = total; base = own; label = n.label }
        }
        if base >= 14 { reasons.append(.init(kind: .network, label: label)) }
        return best
    }

    func listingScore(_ p: PreparedChannel, _ listings: [Listing], _ reasons: inout [ChannelMatch.Reason]) -> Int {
        for l in listings {
            if p.pad.contains(" \(l.norm) ") { reasons.append(.init(kind: .listing, label: l.norm)); return 34 }
            guard l.brand.length >= 4, p.brand.length >= 4, l.brand.startsWith(p.brand) || p.brand.startsWith(l.brand) else { continue }
            guard let a = l.number, let b = p.number else { return 14 }
            if a != b { return -16 }
            reasons.append(.init(kind: .listing, label: l.norm))
            return 26
        }
        return 0
    }
}
