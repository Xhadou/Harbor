import Foundation
@testable import HarborKit
@testable import HarborUI
import Testing

/// What Settings › Storage and Data usage draw and ask.
@MainActor
struct UsagePagesTests {
    @Test func theRingIsFullAndNothingInItIsTooSmallToSee() {
        #expect(RingArc.of([0, 0]) == [RingArc(), RingArc()])
        #expect(RingArc.of([0, 7]) == [RingArc(), RingArc(length: 1)])
        let arcs = RingArc.of([90_000_000_000, 0, 10_000_000_000, 5]), all = arcs.filter { $0.length > 0 }
        #expect(all.count == 3 && abs(all.reduce(0) { $0 + $1.length + RingArc.gap } - 1) < 1e-9)
        #expect(arcs[3].length == RingArc.least && abs(arcs[0].length / arcs[2].length - 9) < 1e-9)
        // One after the other, and one that takes nothing waits where it would begin.
        #expect(arcs[0].start == 0 && abs(arcs[2].start - arcs[0].length - RingArc.gap) < 1e-9 && arcs[1].start == arcs[2].start)
    }

    @Test func sizesAreWritten() {
        #expect(sizeWords(0) == "0 MB" && sizeWords(-3) == "0 MB")
        #expect(sizeWords(27_100_000_000) == "27.1 GB" && sizeWords(8_274_000_000) == "8.3 GB" && sizeWords(412_600_000_000) == "413 GB")
        #expect(sizeWords(106_922_512) == "107 MB" && sizeWords(4_240_000) == "4.2 MB" && sizeWords(999_800_000) == "1 GB" && sizeWords(16_384) == "16 kB")
        #expect(facts(["4K", nil, "", "8.4 GB"]) == "\u{2068}4K\u{2069} · \u{2068}8.4 GB\u{2069}")
        // In Arabic the first stands on the right, whatever it begins with.
        #expect(facts(["4K", "8.4 GB"], in: "ar") == "\u{200F}\u{2068}4K\u{2069} · \u{2068}8.4 GB\u{2069}")
        #expect(facts([nil]).isEmpty && facts([nil], in: "ar").isEmpty)
    }

    private func saved(_ name: String, by who: String?, episode: Int? = nil) -> DownloadItem {
        var d = DownloadItem(id: UUID().uuidString, titleId: name, type: episode == nil ? "movie" : "series", name: name, videoId: name, source: DownloadSource(AddonStream(addonId: "", addonName: "")), path: "/x", startedAt: 1)
        d.savedBy = who
        if let episode { d.season = 2; d.episode = episode; d.episodeName = "Tides" }
        return d
    }

    @Test func aQuestionSaysWhatGoes() {
        let one = DeleteQuestion([saved("Glass Harbor", by: "me")], bytes: 8_400_000_000, for: "me")
        #expect(one.title == "Delete Glass Harbor" && one.text == facts(["8.4 GB"]))
        let episode = DeleteQuestion([saved("Low Tide", by: "me", episode: 3)], bytes: 1_000_000_000, of: "Low Tide", for: "me")
        #expect(episode.text.contains("S2 E3") && episode.text.contains("Tides") && episode.text.contains("1 GB") && !episode.text.contains("other profiles"))
        let show = DeleteQuestion([saved("Low Tide", by: "me", episode: 3), saved("Low Tide", by: "her", episode: 4)], bytes: 2_000_000_000, of: "Low Tide", for: "me")
        #expect(show.title == "Delete 2 downloads, 2 GB?" && show.text == "Low Tide\nSome of these were saved by other profiles.")
        // From before it was written down who saved them: nobody is blamed.
        #expect(DeleteQuestion([saved("a", by: nil), saved("b", by: nil)], bytes: 5_000_000, for: "me").text.isEmpty)
    }

    @Test func settingsHasBothPagesAndSearchFindsThem() throws {
        let storage = try #require(SettingsCatalog.pages.first { $0.id == "storage" }), usage = try #require(SettingsCatalog.pages.first { $0.id == "usage" })
        // One tab each: no strip of tabs over them.
        #expect(storage.tabs.count == 1 && usage.tabs.count == 1)
        let hits = SettingsCatalog.pages.flatMap { p in p.tabs.flatMap { t in t.sections.flatMap { s in s.rows.map { SettingsCatalog.Hit(page: p, tab: t, row: $0) } } } }
        let index = SettingsCatalog.search(hits)
        func pages(_ q: String) -> [String] { index.matches(q).prefix(4).map { hits[$0].page.id } }
        for q in ["data usage", "bandwidth", "uploaded", "metered"] { #expect(pages(q).contains("usage"), "\(q)") }
        for q in ["storage", "storage full", "free up space", "clear cache", "delete watched", "temporary files", "stream cache"] { #expect(pages(q).contains("storage"), "\(q)") }
        let ids = (storage.tabs + usage.tabs).flatMap { $0.sections.flatMap { $0.rows.map(\.id) } }
        #expect(Set(ids).count == ids.count)
    }
}

extension Households {
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct StoragePageTests {
        private let house = Household()

        private func harbor(on p: Profile) async throws -> (AppModel, StorageDesk, Loopback) {
            try? FileManager.default.removeItem(at: AppPaths.support.appending(path: "downloads.json"))
            let web = try await house.serve(), app = try await house.app(web, on: p)
            app.extras.downloads.host.stand = StandFetcher()
            app.extras.storage.leave(); app.extras.usage.leave()
            return (app, app.extras.storage, web)
        }

        private func watched(_ id: String, _ bytes: Int, by who: String) -> DownloadItem {
            var d = DownloadItem(id: UUID().uuidString, titleId: id, type: "movie", name: id, videoId: id, source: DownloadSource(AddonStream(addonId: "", addonName: "")), path: "/nowhere/\(id).mkv", startedAt: 1)
            d.status = .done; d.received = Int64(bytes); d.total = Int64(bytes); d.savedBy = who
            d.seenBefore = false; d.watchedAt = 1
            return d
        }

        /// Downloads that would go at once are named before the choice counts.
        @Test func aRuleThatDeletesAtOnceAsksFirst() async throws {
            let me = house.me, (app, desk, web) = try await harbor(on: me)
            defer { _ = web }
            app.deleteWatched(.week)
            #expect(desk.deletesWatched == .week && app.center.dialog == nil)
            app.deleteWatched(.never)
            app.extras.downloads.take([watched("tt31", 5_000_000, by: me.syncId)])
            app.deleteWatched(.now)
            #expect(app.center.dialog != nil && desk.deletesWatched == .never)
            app.center.closeDialog()
            #expect(desk.deletesWatched == .never)
            // Back to never is no question.
            app.deleteWatched(.never)
            #expect(app.center.dialog == nil)
        }

        @Test func aChildHasNeitherPage() async throws {
            let (app, desk, web) = try await harbor(on: house.child)
            defer { _ = web }
            #expect(!app.canOpenSettings && !desk.mayBeSeen && !app.extras.usage.mayBeSeen)
        }
    }
}

/// The pages behind "More settings".
@MainActor
struct MorePagesTests {
    @Test func everyPageIsInTheSidebarOrSaysWhatItIsFor() {
        let more = SettingsCatalog.pages.filter { $0.under != nil }
        #expect(SettingsCatalog.pages.count - more.count == 11 && more.count == 15)
        #expect(more.allSatisfy { $0.about?.isEmpty == false })
        #expect(SettingsGroup.allCases.allSatisfy { g in more.contains { $0.under == g } })
    }

    @Test func backGoesFromAPageToAllOfThemAndThenOut() {
        let center = SettingsCenter()
        #expect(!center.back())
        center.show(page: "storage")
        #expect(center.forward && center.back() && center.page == "more" && !center.forward)
        #expect(!center.back() && center.page == "more")
    }

    /// Tiles stand two beside each other: down stays in its column, and sideways goes to the other.
    @Test func theArrowsFollowTheTiles() {
        let keys = SettingsKeys()
        func put(_ id: String, _ x: Double, _ y: Double) { keys.place(id, .init(frame: CGRect(x: x, y: y, width: 400, height: 66))) }
        put("a", 0, 0); put("b", 410, 0); put("c", 0, 76); put("d", 410, 76); put("e", 0, 200)
        keys.move(1); #expect(keys.lit == "a")
        keys.aside(1, leftToRight: true); #expect(keys.lit == "b")
        keys.move(1); #expect(keys.lit == "d")
        keys.move(1); #expect(keys.lit == "e")
        keys.move(-1); #expect(keys.lit == "c")
        keys.move(-1); keys.move(-1); #expect(keys.lit == "a")
        keys.aside(1, leftToRight: false); #expect(keys.lit == "a")
        keys.aside(-1, leftToRight: false); #expect(keys.lit == "b")
    }
}
