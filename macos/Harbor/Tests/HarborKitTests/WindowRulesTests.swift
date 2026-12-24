import CoreGraphics
import Foundation
import Testing

@testable import HarborKit

@Suite struct WindowRulesTests {
    @Test func theFirstWindowKeepsToTheScreen() {
        #expect(WindowRules.firstSize(in: CGSize(width: 1512, height: 944)) == CGSize(width: 1280, height: 800))
        #expect(WindowRules.firstSize(in: CGSize(width: 1280, height: 700)) == CGSize(width: 1203, height: 658))
    }

    @Test func afterFullScreenItCanGoToTheMiddle() {
        #expect(WindowRules.centred(CGSize(width: 1000, height: 600), in: CGRect(x: 100, y: 50, width: 1400, height: 800)) == CGRect(x: 300, y: 150, width: 1000, height: 600))
        // Larger than the screen, it starts at its corner.
        #expect(WindowRules.centred(CGSize(width: 2000, height: 600), in: CGRect(x: 0, y: 0, width: 1400, height: 800)).minX == 0)
        #expect(WindowRules.fills(CGRect(x: 0, y: 70, width: 1512, height: 874), CGRect(x: 0, y: 70, width: 1512, height: 875)))
        #expect(!WindowRules.fills(CGRect(x: 0, y: 70, width: 1280, height: 800), CGRect(x: 0, y: 70, width: 1512, height: 875)))
    }

    @Test func borderlessIsNoChoiceOnAMac() {
        #expect(FullScreenKind(setting: "borderless") == .real)
        #expect(FullScreenKind(setting: nil) == .real)
        #expect(FullScreenKind(setting: "maximized") == .filled)
    }

    @Test func controlAndTabGoFromSectionToSection() {
        #expect(SectionKeys.step("Tab", control: true, shift: false, others: false) == .by(1))
        #expect(SectionKeys.step("Tab", control: true, shift: true, others: false) == .by(-1))
        #expect(SectionKeys.step("3", control: true, shift: false, others: false) == .to(2))
        #expect(SectionKeys.step("0", control: true, shift: false, others: false) == nil)
        #expect(SectionKeys.step("3", control: true, shift: true, others: false) == nil)
        #expect(SectionKeys.step("Tab", control: false, shift: false, others: false) == nil)
        #expect(SectionKeys.step("Tab", control: true, shift: false, others: true) == nil)
    }

    @Test func aWheelsStepsAddUpAndTurnAtOnce() {
        var g = Glide()
        g.turn(40, from: 0, moving: false, within: 0...1000)
        g.turn(40, from: 10, moving: true, within: 0...1000)
        #expect(g.target == 80)
        // The other way starts from where the page is, not from where it was going.
        g.turn(-40, from: 50, moving: true, within: 0...1000)
        #expect(g.target == 10)
        g.turn(-100, from: 50, moving: true, within: 0...1000)
        #expect(g.target == 0)
        let some = g.next(from: 50, after: 1 / 60)
        #expect(some < 50 && some > 0)
        #expect(g.next(from: 0.3, after: 1 / 60) == 0)
    }

    @Test func aPictureStaysInItsPlace() {
        var z = PictureZoomRules()
        let size = CGSize(width: 400, height: 600)
        z.push(to: CGSize(width: 50, height: 50), size: size)
        #expect(z.pan == .zero)
        z.zoom(by: 1.25, size: size); z.zoom(by: 1.6, size: size)
        #expect(z.percent == 200)
        z.push(to: CGSize(width: 500, height: -500), size: size)
        #expect(z.pan == CGSize(width: 200, height: -300))
        z.zoom(by: 0.1, size: size)
        #expect(z.scale == 1 && z.pan == .zero)
        z.zoom(by: 100, size: size)
        #expect(z.scale == 8)
    }

    @Test func aPartysPagesHaveTheRoomsNames() {
        #expect(PartyRoutes.kind("library") == "queue")
        #expect(PartyRoutes.place("queue") == "library")
        #expect(PartyRoutes.kind("calendar") == nil)
        let s = RoomSummons(view: "queue", label: "My Library")
        #expect(RoomSummons(s.json)?.view == "queue")
        #expect(RoomSummons(RoomSummons(addon: "org.x", label: "X").json)?.addon == "org.x")
        let at = RoomPlace(kind: "person", about: "287")
        #expect(at.json["personId"]?.int == 287)
        #expect(RoomPlace(at.json)?.about == "287")
        #expect(RoomPlace(RoomPlace(kind: "service", about: "netflix").json)?.about == "netflix")
    }

    @Test func theSleepTimerInWords() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(SleepTimer.at(now.addingTimeInterval(3725), minutes: 120).status(now)?.contains("1:02:05") == true)
        #expect(SleepTimer.off.status(now) == nil)
        #expect(SleepTimer.episodes(3).status(now)?.contains("3") == true)
    }

    @Test func theServersKeyIsKnown() {
        #expect(Keymap().action(for: KeyStroke(key: "s", ctrl: true, alt: true)) == .restartServer)
    }
}

struct ScaleRulesTests {
    @Test func stepsAndEnds() {
        #expect(ScaleRules.stepped(1, by: 1) == 1.05)
        #expect(ScaleRules.stepped(1.6, by: 1) == 1.6)
        #expect(ScaleRules.stepped(0.8, by: -1) == 0.8)
        #expect(ScaleRules.clamped(.nan) == 1)
        #expect(ScaleRules.text(1.05) == "105%")
        var k = 1.0
        for _ in 0..<7 { k = ScaleRules.stepped(k, by: 1) }
        #expect(ScaleRules.text(k) == "135%")
    }

    @Test func aSmallWindowKeepsRoomForItsPages() {
        #expect(ScaleRules.fitting(1.5, CGSize(width: 1440, height: 900)) == 1.5)
        #expect(ScaleRules.fitting(1.5, CGSize(width: 800, height: 900)) == 1.25)
        #expect(ScaleRules.fitting(1.5, CGSize(width: 640, height: 480)) == 1)
        #expect(ScaleRules.fitting(0.8, CGSize(width: 640, height: 480)) == 0.8)
    }
}
