import Foundation
import Testing
@testable import HarborKit

/// Live TV's rules against what the TypeScript answered (scripts/native-livetv-goldens.mjs).
struct LiveGoldenTests {
    static let golden = Result { try Golden.load("livetv") }
    let g: JSON
    init() throws { g = try Self.golden.get() }

    static let now = 1_797_940_800_000

    static func channel(_ j: JSON) -> LiveChannel {
        var attrs = ChannelAttrs()
        for p in j["attrs"]?.array ?? [] { attrs[p[0]!.string!] = p[1]!.string! }
        return LiveChannel(id: j["id"]!.string!, tvgId: j["tvgId"]?.string, name: j["name"]!.string!, logo: j["logo"]?.string, group: j["group"]?.string,
                           url: j["url"]!.string!, catchupSource: j["catchupSource"]?.string, durationSec: j["durationSec"]?.double, attrs: attrs)
    }
    static func json(_ c: LiveChannel) -> JSON.Object {
        ["id": .string(c.id), "tvgId": JSON(c.tvgId), "name": .string(c.name), "logo": JSON(c.logo), "group": JSON(c.group), "url": .string(c.url), "catchupSource": JSON(c.catchupSource),
         "durationSec": c.durationSec.map { JSON($0) } ?? .null, "attrs": .array(c.attrs.pairs.map { [.string($0.key), .string($0.value)] })]
    }
    static func strings(_ a: [String]) -> JSON { .array(a.map { .string($0) }) }
    func same(_ expected: JSON?, _ actual: JSON, _ what: String = "") {
        if let d = jsonDifference(expected!, actual) { Issue.record("\(what) \(d)") }
    }

    @Test func playlists() {
        for (i, p) in g["m3u"]!.array!.enumerated() {
            let text = p["text"]!.string!, bytes = Array(text.utf8)
            let channels = M3U.parse(text, baseId: "pl-1")
            same(p["channels"], .array(channels.map { c in
                var o = Self.json(c)
                o["headers"] = .object(JSON.Object(c.headers.map { ($0.key, .string($0.value)) }))
                o["decor"] = JSON(Dividers.isDivider(c.name))
                return .object(o)
            }), "playlist \(i)")
            same(p["guides"], Self.strings(M3U.headerGuideUrls(bytes, base: "https://host.example.com/live/playlist.m3u")), "guides \(i)")
            same(p["written"], .string(M3U.write(channels, epgUrl: "https://e.example.com/\"x\".xml")), "written \(i)")
        }
        for d in g["dividers"]!.array! { #expect(Dividers.isDivider(d[0]!.string!) == d[1]!.bool!, "\(d[0]!)") }
        for d in g["derived"]!.array! { same(d[1], Self.strings(M3U.derivedGuideUrls(d[0]!.string!)), d[0]!.string!) }
        for f in g["fileNames"]!.array! {
            let wanted = f[1]!.string!
            #expect(M3U.fileName(f[0]!.string!).dropLast(14) == wanted.dropLast(14))
        }
    }

    @Test func sources() throws {
        for s in g["shapes"]!.array! {
            let shape: JSON = switch ProviderShape(try #require(PlaylistSource(s[0]!))) {
            case .xtream(let c): ["kind": "xtream", "creds": ["base": .string(c.base), "username": .string(c.username), "password": .string(c.password)]]
            case .m3u(let url, let middleware): ["kind": "m3u", "url": .string(url), "middleware": JSON(middleware)]
            case .guide(let url): ["kind": "epg", "url": .string(url)]
            case .invalid(let why): ["kind": "invalid", "reason": .string(why)]
            }
            same(s[1], shape, s[0]!.serialized)
        }
        for e in g["entries"]!.array! {
            var f = PlaylistForm()
            let from = e[0]!
            f.name = from["name"]!.string!; f.kind = .init(rawValue: from["kind"]!.string!)!; f.url = from["url"]!.string!; f.epgUrl = from["epgUrl"]!.string!
            f.server = from["xtream"]!["server"]!.string!; f.username = from["xtream"]!["username"]!.string!; f.password = from["xtream"]!["password"]!.string!
            same(e[1], .object(f.entry(id: "pl-9").raw), from.serialized)
        }
    }

    @Test func catchUp() {
        let t = g["catchupTimes"]!, start = t["start"]!.int!, end = t["end"]!.int!
        for (i, c) in g["catchup"]!.array!.enumerated() {
            let ch = Self.channel(c[0]!)
            #expect(Catchup(ch)?.rawValue == c[1]!.string, "\(i)")
            #expect(Catchup.url(ch, startMs: start, endMs: end, nowMs: Self.now) == c[2]!.string, "\(i)")
            #expect(Catchup.url(ch, startMs: start, endMs: start + 1000, nowMs: Self.now) == c[3]!.string, "\(i)")
        }
    }

    @Test func groups() {
        let gb = GroupRelevance(region: "GB", languages: ["French", "German"]), us = GroupRelevance(region: "US", languages: ["English"])
        for r in g["groups"]!.array! {
            let name = r[0]!.string!
            #expect(gb.score(name) == r[1]!.int, "\(name)")
            #expect(us.score(name) == r[2]!.int, "\(name)")
            #expect(ChannelCountry.of(group: name)?.code == r[3]!.string, "\(name)")
            #expect(ChannelCountry.strippingPrefix(name) == r[4]!.string, "\(name)")
        }
        let names = g["groups"]!.array!.map { $0[0]!.string! }
        for s in g["sortedGroups"]!.array! {
            same(s[2], Self.strings(GroupRelevance(region: s[0]!.string!, languages: s[1]!.array!.compactMap(\.string)).sorted(names)), s[0]!.string!)
        }
        for a in g["arabic"]!.array! {
            #expect(ArabicText.matches(a[0]!.string!, a[1]!.string!) == a[2]!.bool, "\(a)")
            #expect(ArabicText.normalized(a[0]!.string!) == a[3]!.string, "\(a)")
        }
        same(g["userGroups"], Self.strings(ChannelOrder.groups(["a", "b", "c", "d"], GroupPrefs(pinned: ["d", "x", "b"], hidden: ["c"]))))
    }

    @Test func channels() {
        let all = g["channels"]!.array!.map(Self.channel)
        same(g["sortedChannels"], Self.strings(GroupRelevance(region: "US", languages: ["English"]).sorted(all).map(\.id)))
        same(g["userOrder"], Self.strings(ChannelOrder.channels(all, pinned: [all[5].id, "gone", all[1].id, all[3].id], plays: [all[3].id: 4, all[8].id: 3, all[10].id: 2, all[12].id: 9]).map(\.id)))
        for n in g["networks"]!.array! {
            let region = n[0]!.string!, rows = TopNetworks.rows(region: region), inRegion = TopNetworks.inRegion(all, region)
            same(n[1], .array(rows.map { [.string($0.id), .string($0.title), JSON($0.networks.count)] }), region)
            same(n[2], Self.strings(inRegion.map(\.id)), region)
            same(n[3], .array(TopNetworks.resolve(inRegion, rows.flatMap(\.networks)).map { [.string($0.network.id), .string($0.channel.id)] }), region)
            same(n[4], Self.strings(TopNetworks.promoted(all, rows, among: inRegion).map(\.id)), region)
        }
        let c = ChannelCountry.index(all)
        same(g["countries"], .array(c.countries.map { [.string($0.country.code), .string($0.country.name), .string($0.country.short), JSON($0.count), Self.strings(c.channels[$0.country.code]!.map(\.id))] }))
    }

    @Test func guide() {
        let e = g["guide"]!, text = e["text"]!.string!
        let guide = XMLTVReader.parse(text).index(now: Self.now)
        for c in e["channels"]!.array! {
            #expect(guide.channels[c[0]!.string!]?.name == c[1]!.string)
            #expect(guide.channels[c[0]!.string!]?.icon == c[2]!.string)
        }
        #expect(guide.channels.count == e["channels"]!.array!.count)
        // Both by channel and start: the guide keeps them that way.
        let wanted = e["programmes"]!.array!
        #expect(guide.programmeCount == wanted.count)
        for p in wanted {
            let found = guide.slots(p["channelTvgId"]!.string!).map(guide.programme).first { $0.startMs == p["startMs"]!.int! }
            #expect(found == Programme(title: p["title"]!.string!, description: p["description"]?.string, category: p["category"]?.string, icon: p["iconUrl"]?.string, startMs: p["startMs"]!.int!, endMs: p["endMs"]!.int!))
        }
        for t in g["times"]!.array! { #expect(XMLTVReader.time(t[0]!.string!) == t[1]!.int, "\(t[0]!)") }

        for m in g["matched"]!.array! {
            let rows = m[1]!.array!, channels = rows.map { Self.channel($0[0]!) }
            let match = GuideMatch(guide: guide, channels: channels, offsetHours: m[0]!.double!, overrides: ["j": "jaz", "k": "not there"])
            for (ch, row) in zip(channels, rows) {
                same(row[1], .array(match.slots(ch).map { [.string(guide.title($0)), JSON($0.startMs), JSON($0.endMs)] }), "\(m[0]!) \(ch.id)")
                let on = match.now(ch, Self.now)
                #expect(on.current?.title == row[2]!.string, "\(ch.id)")
                #expect(on.next?.title == row[3]!.string, "\(ch.id)")
            }
        }
    }

    @Test func xtream() async throws {
        let e = g["xtream"]!
        let creds = try #require(XtreamCreds(server: "http://H.example.com:8080/x/", username: "us er", password: "p&ss/ü"))
        same(e["creds"], ["base": .string(creds.base), "username": .string(creds.username), "password": .string(creds.password)])
        let net = FakeLive { url in Data(e["answers"]![WebURL(url)?.parameter("action") ?? ""]!.serialized.utf8) }
        let x = Xtream(creds, transport: net)
        same(e["live"], .array(try await x.channels(baseId: "pl-1", container: .ts).map { .object(Self.json($0)) }), "live")
        same(e["films"], .array(try await x.films(baseId: "pl-1").map { .object(Self.json($0)) }), "films")
        same(e["series"], .array(try await x.series(baseId: "pl-1").map { .object(Self.json($0)) }), "series")
        // Here in order at once; there whoever shows them sorts.
        let short = await x.shortGuide("11"), shortWanted = e["short"]!.array!.sorted { $0["startMs"]!.int! < $1["startMs"]!.int! }
        #expect(short.map(\.title) == shortWanted.map { $0["title"]!.string! })
        #expect(short.map(\.startMs) == shortWanted.map { $0["startMs"]!.int! })
        #expect(short.map(\.description) == shortWanted.map { $0["description"]?.string })
        let episodes = try await x.episodes(seriesId: "7", logo: "https://i.example.com/s.png")
        let wanted = e["episodes"]!.array!.sorted { $0["url"]!.string! < $1["url"]!.string! }
        #expect(episodes.map(\.url) == wanted.map { $0["url"]!.string! })
        #expect(episodes.map(\.logo) == wanted.map { $0["logo"]?.string })
        #expect(episodes.map(\.durationSec) == wanted.map { $0["durationSec"]?.double })
        // The same questions, in whatever order.
        #expect(Set(net.asked) == Set(e["asked"]!.array!.map { $0.string! }))
        for b in g["base64"]!.array! { #expect(Xtream.decode(b[0]!.string!) == b[1]!.string, "\(b[0]!)") }
    }

    @Test func filmsAndSeries() {
        for t in g["titles"]!.array! {
            let n = t[0]!.string!, se = VodTitle.episode(n)
            #expect(VodTitle.clean(n) == t[1]!.string, "\(n)")
            #expect(VodTitle.year(n) == t[2]!.int, "\(n)")
            #expect(se?.season == t[3]!["season"]?.int, "\(n)")
            #expect(se?.episode == t[3]!["episode"]?.int, "\(n)")
            #expect(VodTitle.show(n) == t[4]!.string, "\(n)")
        }
        let rows = g["vod"]!["channels"]!.array!
        for r in rows {
            let ch = Self.channel(r[0]!)
            #expect(VodKind(ch).rawValue == r[1]!.string, "\(ch.name) \(ch.url)")
            #expect(VodKind.isLive(ch) == r[2]!.bool, "\(ch.name) \(ch.url)")
        }
        let lib = VodLibrary(rows.map { Self.channel($0[0]!) }, playlistId: "pl-1"), wanted = g["vod"]!["library"]!
        #expect(lib.films.map(\.title) == wanted["movies"]!.array!.map { $0["title"]!.string! })
        #expect(lib.films.map(\.year) == wanted["movies"]!.array!.map { $0["year"]?.int })
        #expect(lib.series.map(\.title) == wanted["series"]!.array!.map { $0["title"]!.string! })
        #expect(lib.series.map { $0.episodes.map { "\($0.season):\($0.episode):\($0.url)" } } == wanted["series"]!.array!.map { $0["episodes"]!.array!.map { "\($0["season"]!.int!):\($0["episode"]!.int!):\($0["url"]!.string!)" } })
    }
}

/// Playlists and guides from memory; every address asked for is kept to look at.
final class FakeLive: LiveTransport {
    private let asked_ = Locked<[String]>([])
    private let answer: @Sendable (String) throws -> Data
    private let piece: Int
    init(piece: Int = 1 << 16, _ answer: @escaping @Sendable (String) throws -> Data) { self.answer = answer; self.piece = piece }
    var asked: [String] { asked_.withLock { $0 } }

    func fetch(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        asked_.withLock { $0.append(request.url) }
        let d = try answer(request.url)
        var i = d.startIndex
        while i < d.endIndex {
            let j = min(d.endIndex, i + piece)
            try receive(d.subdata(in: i..<j))
            i = j
        }
    }
}
