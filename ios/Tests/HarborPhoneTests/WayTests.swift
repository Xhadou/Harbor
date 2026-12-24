import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct WayTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, type: "movie", name: id) }

    @Test func eachTabKeepsItsOwnWay() {
        let way = Way()
        way.open(.library)
        #expect(way.steps[.home]?.count == 1)
        way.tab = .search
        way.open(.calendar)
        #expect(way.steps[.search]?.count == 1)
        way.back()
        #expect(way.steps[.search]?.isEmpty == true)
        #expect(way.steps[.home]?.count == 1)
        way.back()
        #expect(way.steps[.search]?.isEmpty == true)
    }

    @Test func pagesTheModelOpensLandOnTheOpenTab() {
        let app = AppModel(), way = Way()
        way.app = app
        way.follow(app)
        way.tab = .discover
        way.open(film("tt1"), from: "row|tt1")
        #expect(way.steps[.discover]?.last?.from == "row|tt1")
        app.open(film("tt2"))
        #expect(way.steps[.discover]?.count == 2)
        #expect(way.steps[.discover]?.last?.from == nil)
        #expect(app.pages.isEmpty)
    }

    @Test func placesOfTheModelFindTheirTab() {
        let app = AppModel(), way = Way()
        way.app = app
        way.follow(app)
        app.turnsTo?(.calendar)
        #expect(way.tab == .library)
        #expect(way.steps[.library]?.map(\.what) == [.place(.calendar)])
        app.turnsTo?(.addons)
        #expect(way.settings?.page == "addons")
        app.turnsTo?(.home)
        #expect(way.tab == .home)
        #expect(way.settings == nil)
    }
}

struct CardSizeTests {
    @Test(arguments: [320, 375, 402, 440] as [CGFloat]) func aRowAlwaysShowsPartOfTheNextCard(page: CGFloat) {
        let free = page - Theme.inset, step = CardSize.poster(page) + Theme.gap
        let shown = free / step
        #expect(shown - shown.rounded(.down) > 0.05)
        #expect(CardSize.wide(page) + Theme.inset + Theme.gap < page)
        #expect(CardSize.across(page) == 3)
    }
}
