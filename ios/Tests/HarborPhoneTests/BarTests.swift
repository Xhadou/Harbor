import SwiftUI
import Testing
@testable import HarborPhone

struct BarRuleTests {
    /// Where the page goes, and whether it counts as pulled back at the end.
    private func back(_ way: [CGFloat], most: CGFloat = 5000, from: BarRule = BarRule()) -> Bool {
        var r = from
        for y in way { r.moved(to: y, of: most, on: "home") }
        return r.back
    }

    @Test func aClearPullUpBringsItBackWhereverThePageStands() {
        #expect(!back([0, 200, 900]))
        #expect(!back([0, 900, 880]))
        #expect(back([0, 900, 888, 876]))
        // A flick, between two frames.
        #expect(back([0, 3000, 2900]))
    }

    @Test func aTremblingFingerDoesNot() {
        #expect(!back([0, 900, 892, 900, 888, 896, 884, 892, 900]))
        // Counted from the lowest point, not from the first.
        #expect(!back([0, 100, 90, 500, 480]))
    }

    @Test func downAgainItMayShrink() {
        #expect(!back([0, 900, 860, 880]))
        #expect(back([0, 900, 860, 864]))
        #expect(back([0, 900, 860, 700, 702]))
        #expect(!back([0, 900, 860, 700, 710]))
    }

    /// Thrown past its end the page comes back by itself.
    @Test func aBounceIsNoPull() {
        #expect(!back([0, 900, 1000, 1060, 1090, 1040, 1000], most: 1000))
        #expect(back([0, 1060, 1000, 976], most: 1000))
        #expect(!back([0, -60, 0, 40], most: 1000))
        // A page shorter than the screen only bounces.
        #expect(!back([0, 80, 0, -80, 0], most: 0))
    }

    /// Back from a page that was scrolled down, to one that stands at its top or further down.
    @MainActor @Test func aPageShownAgainAtItsTopHasTheBarWhole() {
        let desk = BarDesk()
        func leave() { desk.moved(PageSpot(y: 0, most: 5000), on: "title"); desk.touched(); desk.moved(PageSpot(y: 400, most: 5000), on: "title") }
        leave()
        #expect(desk.shrunk)
        desk.comesBack(PageSpot(y: 900, most: 5000), on: "home")
        #expect(desk.shrunk)
        leave()
        desk.comesBack(PageSpot(y: 0, most: 5000), on: "home")
        #expect(!desk.shrunk && desk.holds)
    }

    /// iOS doesn't say it has shrunk the bar, so this follows what it was seen to do.
    @Test func itIsShrunkOnceOneMovementTookThePageFarDown() {
        var r = BarRule()
        func go(_ way: CGFloat...) { for y in way { r.moved(to: y, of: 5000, on: "home") } }
        go(0, 48)
        #expect(!r.shrunk)
        // Three small ones are not a long one.
        r.touched(); go(90)
        r.touched(); go(130)
        #expect(!r.shrunk)
        r.touched(); go(210)
        #expect(r.shrunk)
        go(180)
        #expect(!r.shrunk)
        r.touched(); go(300)
        #expect(r.shrunk)
        // At its top iOS has it whole by itself.
        go(0)
        #expect(!r.shrunk)
        // A page that opens begins with it whole; one that is come back to, far down, leaves it as it is.
        go(100)
        #expect(r.shrunk && !r.back)
        r.moved(to: 0, of: 5000, on: "title")
        #expect(!r.shrunk && r.back)
        r.moved(to: 100, of: 5000, on: "title")
        r.moved(to: 100, of: 5000, on: "home")
        #expect(r.shrunk && !r.back)
        r.opens()
        #expect(!r.shrunk)
    }

    /// Rows that came to nothing go, and the page ends sooner: nobody pulled.
    @Test func aPageThatGetsShorterIsNoPull() {
        var r = BarRule()
        r.moved(to: 0, of: 900, on: "music")
        r.moved(to: 800, of: 900, on: "music")
        r.moved(to: 800, of: 400, on: "music")
        #expect(!r.back && r.shrunk)
        r.moved(to: 370, of: 400, on: "music")
        #expect(r.back)
    }

    @Test func anotherPageStartsAnew() {
        var r = BarRule()
        r.moved(to: 900, of: 5000, on: "home")
        r.moved(to: 0, of: 5000, on: "title")
        #expect(!r.back)
        r.moved(to: 300, of: 5000, on: "title")
        r.moved(to: 270, of: 5000, on: "title")
        #expect(r.back)
    }

    @Test func anotherTabHasItWhole() {
        var r = BarRule()
        r.moved(to: 900, of: 5000, on: "home")
        r.opens()
        #expect(r.back)
        // A page that stands somewhere in its middle since it was last left hasn't moved.
        r.moved(to: 1200, of: 5000, on: "library")
        #expect(r.back)
        r.moved(to: 1230, of: 5000, on: "library")
        #expect(!r.back)
    }
}

/// What can be seen of the bar says whether it is shrunk: then none of its names shows.
@MainActor
struct BarLookTests {
    @Test func aShrunkBarShowsNoNames() {
        let window = UIView(), bar = UITabBar(), whole = UIView()
        #expect(BarLook.names(in: nil) == nil && BarLook.names(in: window) == nil)
        window.addSubview(bar); bar.addSubview(whole)
        #expect(BarLook.names(in: window) == nil)
        for n in ["Home", "Library", "Search", "Search"] { let l = UILabel(); l.text = n; whole.addSubview(l) }
        #expect(BarLook.names(in: window) == 3)
        whole.alpha = 0
        #expect(BarLook.names(in: window) == 0)
        whole.alpha = 1; whole.isHidden = true
        #expect(BarLook.names(in: window) == 0)
    }
}

@MainActor
struct SearchPressTests {
    private func way() -> Way { Way(door: SettingsWay(), forgets: {}) }

    @Test func fromAWholeBarItOpensThePage() {
        let w = way()
        w.press(.search, shrunk: false)
        #expect(w.tab == .search && !w.wantsKeys)
        // Pressed again there, the field.
        w.press(.search, shrunk: false)
        #expect(w.tab == .search && w.wantsKeys)
    }

    @Test func fromAShrunkBarItOpensTheField() {
        let w = way()
        w.steps[.search] = [Step(what: .kind(.bollywood))]
        w.press(.search, shrunk: true)
        #expect(w.tab == .search && w.wantsKeys && w.steps[.search]?.isEmpty == true)
    }

    /// What was open there stays, and the next press is iOS's own way back to the first page.
    @Test func aPageOpenedFromSearchIsNotLost() {
        let w = way()
        w.steps[.search] = [Step(what: .kind(.bollywood))]
        w.press(.search, shrunk: false)
        #expect(w.steps[.search]?.count == 1 && !w.wantsKeys)
        w.press(.search, shrunk: false)
        #expect(!w.wantsKeys)
    }

    @Test func theOtherTabsOnlyOpen() {
        let w = way()
        w.press(.library, shrunk: true)
        #expect(w.tab == .library && !w.wantsKeys)
        w.wantsKeys = true
        w.startOver()
        #expect(!w.wantsKeys)
    }
}
