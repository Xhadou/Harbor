import CoreGraphics
import Testing
@testable import HarborUI

/// Where a menu stands, and what the keyboard does in it.
struct PanelRulesTests {
    private let room = CGSize(width: 1280, height: 800)
    private let menu = CGSize(width: 240, height: 300)

    private func inside(_ f: CGRect, _ room: CGSize) -> Bool {
        f.minX >= PanelPlace.edge && f.minY >= PanelPlace.edge && f.maxX <= room.width - PanelPlace.edge && f.maxY <= room.height - PanelPlace.edge
    }

    @Test func underWhatWasPressedFromItsLeadingEdge() {
        let button = CGRect(x: 300, y: 100, width: 120, height: 32)
        let p = PanelPlace.find(.under(button), size: menu, in: room, rtl: false)
        #expect(p.frame == CGRect(x: 300, y: 138, width: 240, height: 300))
        #expect(p.corner == CGPoint(x: 0, y: 0))
        let ar = PanelPlace.find(.under(button), size: menu, in: room, rtl: true)
        #expect(ar.frame.maxX == button.maxX)
        #expect(ar.corner == CGPoint(x: 1, y: 0))
    }

    @Test func overItWhereThereIsNoRoomBelow() {
        // The profile at the sidebar's foot.
        let p = PanelPlace.find(.under(CGRect(x: 16, y: 756, width: 120, height: 28)), size: menu, in: room, rtl: false)
        #expect(p.frame.maxY == 756 - PanelPlace.gap)
        #expect(p.corner == CGPoint(x: 0, y: 1))
    }

    @Test func theOtherWayRoundAtTheWindowsSide() {
        let button = CGRect(x: 1200, y: 100, width: 60, height: 32)
        let p = PanelPlace.find(.under(button), size: menu, in: room, rtl: false)
        #expect(p.frame.maxX == button.maxX)
        #expect(p.corner.x == 1)
        let ar = PanelPlace.find(.under(CGRect(x: 20, y: 100, width: 60, height: 32)), size: menu, in: room, rtl: true)
        #expect(ar.frame.minX == 20)
    }

    @Test func aLongListIsAsTallAsTheRoomThereIs() {
        let p = PanelPlace.find(.under(CGRect(x: 300, y: 300, width: 100, height: 32)), size: CGSize(width: 240, height: 2000), in: room, rtl: false)
        #expect(p.frame.minY == 338)
        #expect(p.frame.maxY == room.height - PanelPlace.edge)
    }

    @Test func alwaysInsideTheWindow() {
        let small = CGSize(width: 640, height: 420)
        for size in [menu, CGSize(width: 700, height: 900), CGSize(width: 200, height: 40)] {
            for x in stride(from: CGFloat(-20), through: 660, by: 68) {
                for y in stride(from: CGFloat(-20), through: 440, by: 46) {
                    let at = CGRect(x: x, y: y, width: 90, height: 30)
                    for rtl in [false, true] {
                        for from in [PanelPlace.From.under(at), .beside(at), .point(at.origin)] {
                            let f = PanelPlace.find(from, size: size, in: small, rtl: rtl).frame
                            #expect(inside(f, small), "\(from) \(size) \(rtl): \(f)")
                        }
                    }
                }
            }
        }
    }

    @Test func atThePointerAndTurnedOverAtTheEnds() {
        let p = PanelPlace.find(.point(CGPoint(x: 400, y: 200)), size: menu, in: room, rtl: false)
        #expect(p.frame.origin == CGPoint(x: 400, y: 200) && p.corner == .zero)
        let low = PanelPlace.find(.point(CGPoint(x: 1200, y: 700)), size: menu, in: room, rtl: false)
        #expect(low.frame.maxX == 1200 && low.frame.maxY == 700 && low.corner == CGPoint(x: 1, y: 1))
        let ar = PanelPlace.find(.point(CGPoint(x: 400, y: 200)), size: menu, in: room, rtl: true)
        #expect(ar.frame.maxX == 400 && ar.corner == CGPoint(x: 1, y: 0))
    }

    @Test func aMenuInsideAMenuStaysOnItsSide() {
        let low = CGPoint(x: 400, y: 600), up = PanelPlace.find(.point(low), size: menu, in: room, rtl: false)
        #expect(up.corner.y == 1)
        // Shorter, it would fit below: it keeps its lower edge where it was.
        let inner = PanelPlace.find(.point(low), size: CGSize(width: 240, height: 80), in: room, rtl: false, kept: up.corner)
        #expect(inner.frame.maxY == up.frame.maxY)
        let button = CGRect(x: 300, y: 100, width: 120, height: 32)
        #expect(PanelPlace.find(.under(button), size: CGSize(width: 240, height: 2000), in: room, rtl: false, kept: .zero).frame.minY == 138)
    }

    @Test func besideADayOnTheSideWithRoom() {
        let day = CGRect(x: 1000, y: 400, width: 150, height: 90)
        #expect(PanelPlace.find(.beside(day), size: menu, in: room, rtl: false).frame.maxX == day.minX - PanelPlace.gap)
        #expect(PanelPlace.find(.beside(CGRect(x: 100, y: 400, width: 150, height: 90)), size: menu, in: room, rtl: false).frame.minX == 250 + PanelPlace.gap)
    }

    @Test func theProfilesPanelStandsBesideTheSidebarNearItsFoot() {
        let pane = CGRect(x: 8, y: 8, width: 240, height: 784), room = CGSize(width: 1200, height: 800), size = CGSize(width: 257, height: 436)
        let p = PanelPlace.find(.pane(pane), size: size, in: room, rtl: false)
        #expect(p.frame.minX == 256 && p.frame.maxY == 782 && p.corner == CGPoint(x: 0, y: 1))
        let ar = PanelPlace.find(.pane(pane.offsetBy(dx: 944, dy: 0)), size: size, in: room, rtl: true)
        #expect(ar.frame.maxX == 944 && ar.frame.maxY == 782 && ar.corner == CGPoint(x: 1, y: 1))
    }

    @Test func theArrowsGoRoundTheEnds() {
        #expect(PanelStep.next(nil, 1, of: 4) == 0)
        #expect(PanelStep.next(nil, -1, of: 4) == 3)
        #expect(PanelStep.next(3, 1, of: 4) == 0)
        #expect(PanelStep.next(0, -1, of: 4) == 3)
        #expect(PanelStep.next(nil, 1, of: 0) == nil)
    }

    @Test func theSideArrowsFollowTheReading() {
        #expect(PanelStep.read(code: 124, characters: nil, shift: false, rtl: false) == .into)
        #expect(PanelStep.read(code: 124, characters: nil, shift: false, rtl: true) == .back)
        #expect(PanelStep.read(code: 123, characters: nil, shift: false, rtl: false) == .back)
        #expect(PanelStep.read(code: 36, characters: "\r", shift: false, rtl: false) == .press)
        #expect(PanelStep.read(code: 48, characters: "\t", shift: true, rtl: false) == .move(-1))
        #expect(PanelStep.read(code: 115, characters: nil, shift: false, rtl: false) == .first)
        #expect(PanelStep.read(code: 119, characters: nil, shift: false, rtl: false) == .last)
        #expect(PanelStep.read(code: 1, characters: "s", shift: false, rtl: false) == .letter("s"))
        #expect(PanelStep.read(code: 44, characters: "/", shift: false, rtl: false) == nil)
    }

    @Test func lettersFindTheLine() {
        let t = ["Action", "Adventure", "Émigré", "Science fiction", "Series"]
        #expect(PanelStep.find("s", in: t, after: nil) == 3)
        #expect(PanelStep.find("s", in: t, after: 3) == 4)
        #expect(PanelStep.find("s", in: t, after: 4) == 3)
        // The same letter again goes on to the next, a word stays.
        #expect(PanelStep.find("ss", in: t, after: 3) == 4)
        #expect(PanelStep.find("se", in: t, after: 3) == 4)
        #expect(PanelStep.find("ad", in: t, after: 0) == 1)
        #expect(PanelStep.find("e", in: t, after: 0) == 2)
        #expect(PanelStep.find("x", in: t, after: 0) == nil)
    }
}
