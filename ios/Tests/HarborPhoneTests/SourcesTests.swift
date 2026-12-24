@testable import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct SourcesTests {
    private func source(_ words: String, addon: String = "Ember", torrent: Bool = false, held: Bool = false) -> ScoredStream {
        var s = AddonStream(json: .object([
            "name": .string(words), "title": .string(words),
            torrent ? "infoHash" : "url": .string(torrent ? String(repeating: "a", count: 40) : "https://example.com/\(words.hashValue).mkv")
        ]))
        s.addonId = addon.lowercased(); s.addonName = addon; s.addonUrl = "https://\(addon.lowercased()).example"
        var p = StreamParser.parse(s)
        if held { p.cached[.tb] = true }
        return ScoredStream(parsed: p, score: 0, reasons: [], tier: .rough)
    }
    private func rows(_ s: [ScoredStream]) -> [TableSource] { SourceTable.readList(s, isEpisode: false, isAnime: false) }
    private let torbox = PickDebrid(slug: .tb, name: "TorBox", queues: true)

    @Test func aRowSaysQualityPictureAndSoundSizeAndOrigin() {
        let w = SourceWords(rows([source("Film.2024.2160p.REMUX.DV.Atmos 18.4 GB", torrent: true, held: true)])[0], services: [torbox])
        #expect(w.quality == "4K")
        #expect(w.picture.hasPrefix("Dolby Vision · ") && w.picture.contains("Atmos"))
        #expect(w.origin == "18.4 GB · Remux · TorBox")
    }

    @Test func aRowThatSaysNothingIsStillARow() {
        let w = SourceWords(rows([source("Something")])[0], services: [])
        #expect(w.quality == "Unknown quality")
        #expect(w.picture.isEmpty)
        #expect(w.origin == "Ember")
    }

    @Test func whatAServiceHasToFetchFirstSaysSo() {
        let w = SourceWords(rows([source("Film 1080p WEB-DL 4.1 GB", torrent: true)])[0], services: [torbox])
        #expect(w.origin == "4.1 GB · WEB-DL · Ember · Not cached yet")
    }

    @Test func theBestMatchIsOnTopOfTheRest() {
        let all = [source("A 720p"), source("B 1080p"), source("C 2160p")], list = rows(all)
        let now = SourceOrder.bestFirst(list, best: all[2], sort: .default)
        #expect(now.rows.map(\.source) == [all[2], all[0], all[1]])
        #expect(now.best == list[2].id)
    }

    @Test func anOrderSomebodyChoseIsLeftAlone() {
        let all = [source("A 720p"), source("C 2160p")], list = rows(all)
        let now = SourceOrder.bestFirst(list, best: all[1], sort: .sizeDesc)
        #expect(now.rows == list && now.best == nil)
        #expect(SourceOrder.bestFirst(list, best: nil, sort: .default).rows == list)
    }

    @Test func aFilterKeepsWhatFitsAndLetsGoOfTheBestThatDoesNot() {
        let all = [source("A 720p"), source("B 1080p"), source("C 2160p")], list = rows(all)
        let fits = SourceTable.listed(list, [.resolution: "1080p"], by: .default, ranked: true, rank: [:])
        #expect(fits.map(\.source) == [all[1]])
        #expect(SourceOrder.bestFirst(fits, best: all[2], sort: .default).best == nil)
        #expect(SourceTable.menus(list, [:]).first { $0.key == .resolution }?.options.map(\.value) == ["4K", "1080p", "720p"])
    }

    @Test func playLooksForItselfOnlyWhereTheSettingsLetIt() {
        let film = TitleRef(id: "tt1", type: "movie", name: "Film")
        var r = SourcesRequest(title: film, videoId: "tt1")
        #expect(SourceFinder(r).stage == .list)
        r.auto = AutoPick(best: true)
        #expect(SourceFinder(r).stage == .looking)
    }

    @Test func nothingToPickByItselfOpensTheList() {
        #expect(AppModel().starting([]) == nil)
        #expect(SourceFinder.ends(raw: 12, saved: false, findsNothing: false, mayAdd: true) == .list)
        #expect(SourceFinder.ends(raw: 0, saved: false, findsNothing: false, mayAdd: true) == .list)
    }

    @Test func whoHasNobodyToAskIsLedToAddons() {
        #expect(SourceFinder.ends(raw: 0, saved: false, findsNothing: true, mayAdd: true) == .nobody)
        // A child can't add one, and what is saved plays without.
        #expect(SourceFinder.ends(raw: 0, saved: false, findsNothing: true, mayAdd: false) == .list)
        #expect(SourceFinder.ends(raw: 0, saved: true, findsNothing: true, mayAdd: true) == .list)
    }

    @Test func aTorrentWithoutAServiceIsNotOpened() {
        let f = SourceFinder(SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"))
        #expect(!f.allows(rows([source("Film 1080p", torrent: true)])[0], AppModel()))
        #expect(f.trouble == "direct-torrent-disabled")
        #expect(f.allows(rows([source("Film 1080p")])[0], AppModel()))
        #expect(f.trouble == nil)
    }

    @Test func theChosenSourceIsWhatIsPlayedFromWhereItWasLeft() {
        let app = AppModel(), all = [source("Show S02E04 1080p"), source("Show S02E04 2160p", addon: "Lantern")]
        let e = Video(id: "tt9:2:4", title: "Four", season: 2, episode: 4)
        app.play(all[1], for: SourcesRequest(title: TitleRef(id: "tt9", type: "series", name: "Show"), videoId: e.id, episode: e, startMs: 90_000), meta: nil, others: all)
        let now = app.playback
        #expect(now?.title.id == "tt9" && now?.videoId == "tt9:2:4")
        #expect(now?.source == all[1].parsed && now?.addon == "Lantern")
        #expect(now?.startMs == 90_000)
    }
}
