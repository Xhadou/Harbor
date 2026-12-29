import Foundation
import Testing
@testable import HarborKit

struct SourceRouteTests {
    private func torrent(_ name: String = "Torrentio", seeders: Int? = 40, held: [DebridSlug] = []) -> ParsedStream {
        var s = AddonStream(addonId: "a", addonName: "A")
        s.infoHash = String(repeating: "ab", count: 20)
        s.name = name
        s.title = "Film.2020.1080p.WEB-DL.x264" + (seeders.map { "\n\u{1F464} \($0)" } ?? "")
        var p = StreamParser.parse(s)
        for d in held { p.cached[d] = true }
        return p
    }
    private let on = TorrentRules(enabled: true), off = TorrentRules(enabled: false)

    @Test func withoutAServiceATorrentComesFromPeers() {
        #expect(SourceRoute.of(torrent(), by: [], torrents: on) == .peers)
        #expect(SourceRoute.of(torrent(), by: [], torrents: off) == .peers)
    }

    @Test func whatAServiceHoldsNeverGoesToPeers() {
        #expect(SourceRoute.of(torrent(held: [.tb]), by: [.rd, .tb], torrents: on) == .services(orPeers: false))
        #expect(SourceRoute.of(torrent(), by: [.rd], torrents: on) == .services(orPeers: true))
        #expect(SourceRoute.of(torrent(), by: [.rd], torrents: off) == .services(orPeers: false))
        // Held by a service the viewer doesn't have.
        #expect(SourceRoute.of(torrent(held: [.ad]), by: [.rd], torrents: on) == .services(orPeers: true))
    }

    @Test func aSourceMarkedAsHeldNowhereTriesPeersFirst() {
        #expect(SourceRoute.of(torrent("[RD download] Torrentio"), by: [.rd], torrents: on) == .peersFirst)
        #expect(SourceRoute.of(torrent("[RD download] Torrentio"), by: [.rd], torrents: off) == .services(orPeers: false))
        #expect(SourceRoute.of(torrent("[RD download] Torrentio", seeders: 1), by: [.rd], torrents: on) == .services(orPeers: false))
    }

    @Test func peersAreAskedAboutAndServicesAreNot() {
        #expect(SourceRoute.asks(torrent(), by: [], torrents: on, consent: false))
        #expect(!SourceRoute.asks(torrent(), by: [], torrents: on, consent: true))
        #expect(!SourceRoute.asks(torrent(), by: [.rd], torrents: on, consent: false))
        #expect(SourceRoute.asks(torrent("[RD download] Torrentio"), by: [.rd], torrents: on, consent: false))
        #expect(!SourceRoute.asks(torrent("[RD download] Torrentio", held: [.rd]), by: [.rd], torrents: on, consent: false))
    }

    @Test func onlyHeldSourcesStartByThemselves() {
        #expect(!SourceRoute.startsItself(torrent(), by: [.rd], torrents: on, consent: false))
        #expect(SourceRoute.startsItself(torrent(), by: [.rd], torrents: on, consent: true))
        #expect(!SourceRoute.startsItself(torrent(), by: [.rd], torrents: off, consent: true))
        #expect(SourceRoute.startsItself(torrent(held: [.rd]), by: [.rd], torrents: off, consent: false))
        var link = AddonStream(addonId: "a", addonName: "A"); link.url = "https://x.test/f.mkv"
        #expect(SourceRoute.startsItself(StreamParser.parse(link), by: [], torrents: off, consent: false))
    }

    @Test func aDownloadPrefersPeersForWhatNoServiceHolds() {
        #expect(SourceRoute.ofDownload(torrent(), held: false, by: [.rd], torrents: on) == .peers)
        #expect(SourceRoute.ofDownload(torrent(), held: true, by: [.rd], torrents: on) == .services(orPeers: false))
        #expect(SourceRoute.ofDownload(torrent(), held: false, by: [.rd], torrents: off) == .services(orPeers: false))
        #expect(SourceRoute.ofDownload(torrent("[RD+] Torrentio"), held: false, by: [.rd], torrents: on) == .services(orPeers: false))
        #expect(SourceRoute.ofDownload(torrent(), held: true, by: [], torrents: on) == .peers)
    }

    @Test func linksToTakeAlong() {
        var s = AddonStream(addonId: "a", addonName: "A")
        #expect(s.link == nil && !s.opensPage)
        s.externalUrl = "https://www.netflix.com/title/1"
        #expect(s.opensPage && s.link == "https://www.netflix.com/title/1" && s.webAddress?.host == "www.netflix.com")
        s.url = "https://x.test/f.mkv"
        #expect(!s.opensPage && s.link == "https://x.test/f.mkv")
        var t = AddonStream(addonId: "a", addonName: "A")
        t.infoHash = String(repeating: "AB", count: 20)
        t.sources = ["tracker:udp://t.test:80/announce", "dht:\(String(repeating: "ab", count: 20))"]
        #expect(t.link == "magnet:?xt=urn%3Abtih%3A\(String(repeating: "ab", count: 20))&tr=udp%3A%2F%2Ft.test%3A80%2Fannounce")
        #expect(t.webAddress == nil)
        t.externalUrl = "file:///etc/hosts"
        #expect(t.webAddress == nil)
    }

    @Test func theListWithServices() {
        let clock = StreamClock(now: Date(timeIntervalSince1970: 1_700_000_000), year: 2023, timeZone: .gmt)
        let asked = StreamChoices.Asked(type: "movie", id: "tt1", name: "Film", year: 2020)
        var choices = StreamChoices(); choices.safety = .off
        let a = torrent().stream
        var b = a; b.infoHash = String(repeating: "cd", count: 20)
        var page = AddonStream(addonId: "a", addonName: "A"); page.externalUrl = "https://p.test/"; page.title = "Film 2020"
        #expect(RankedSources.rank([a, b, page], for: asked, choices: choices, clock: clock).isEmpty)
        let services = SourceServices(slugs: [.rd], holdings: [DebridHoldings(slug: .rd, cachedHashes: [b.infoHash!])])
        let list = RankedSources.rank([a, b, page], for: asked, choices: choices, services: services, pages: true, clock: clock)
        #expect(list.count == 3)
        #expect(list.first { $0.parsed.stream.infoHash == b.infoHash }?.parsed.cached[.rd] == true)
        #expect(RankedSources.rank([a, page], for: asked, choices: choices, services: services, clock: clock).count == 1)
        var own = b; own.addonId = "rd-library"
        #expect(RankedSources.rank([], for: asked, choices: choices, services: SourceServices(slugs: [.rd], library: [own]), clock: clock).count == 1)
    }
}
