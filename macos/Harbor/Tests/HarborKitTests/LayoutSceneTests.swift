import Foundation
import Testing
@testable import HarborKit

/// The layout editor's own rules: one control back to usual, the scenes, the keys.
struct LayoutSceneTests {
    private let picture = "data:image/png;base64,AAAA"

    @Test func oneControlGoesBackToItsPlace() {
        var l = PlayerLayout.standard
        l.move(.audio, to: .topLeft)
        l.move(.speed, to: nil)
        l.setIcon(.play, "paused", picture)
        #expect(l.isChanged(.audio) && l.isChanged(.speed) && l.isChanged(.play) && !l.isChanged(.cast))
        l.reset(.audio)
        #expect(l[.bottomRight] == [.sources, .audio, .subtitles, .pip, .cast, .more, .fullScreen])
        // Only that one: the others stay as they were put.
        #expect(l.hidden.contains(.speed) && l.icon(.play, "paused") == picture)
        l.reset(.speed)
        l.reset(.play)
        #expect(l == .standard)
    }

    @Test func aControlHiddenByUsualIsHiddenAgain() {
        var l = PlayerLayout.standard
        l.move(.chapters, to: .bottomLeft)
        l.reset(.chapters)
        #expect(l.slot(of: .chapters) == nil && l == .standard)
    }

    @Test func itsSizeGoesBackToo() {
        var l = PlayerLayout.standard
        l.setSize(.next, .full)
        #expect(l.isChanged(.next))
        l.reset(.next)
        #expect(l.sizes[.next] == nil && l == .standard)
    }

    @Test func aChannelHasNothingToSkipThrough() {
        let l = PlayerLayout.standard
        #expect(l.shown(.bottomCenter, in: .live) == [.previous, .play, .next])
        #expect(l.shown(.seekLeading, in: .live).isEmpty && l.shown(.seekLeading, in: .together) == [.elapsed])
        #expect(PlayerLayout.Panel.allCases.filter { $0.stands(in: .film) } == [.episodes])
        #expect(PlayerLayout.Panel.allCases.filter { $0.stands(in: .live) }.isEmpty)
        #expect(PlayerLayout.Panel.allCases.filter { $0.stands(in: .together) }.count == 3)
    }

    @Test func keysGoThroughWhatIsShown() {
        let l = PlayerLayout.standard
        #expect(l.next(from: nil, by: 1, in: .film) == .back && l.next(from: .back, by: 1, in: .film) == .title)
        #expect(l.next(from: .previous, by: 1, in: .live) == .play && l.next(from: .previous, by: 1, in: .film) == .seekBack)
        // Round from the first to the last of what is hidden.
        #expect(l.next(from: .back, by: -1, in: .film).map(l.hidden.contains) == true)
    }

    @Test func movedPastWhatTheSceneHides() {
        var l = PlayerLayout.standard
        l.shift(.play, by: -1, in: .live)
        #expect(l[.bottomCenter] == [.play, .previous, .seekBack, .seekForward, .next])
        l.shift(.play, by: -1, in: .live)
        #expect(l[.bottomCenter].first == .play)
        l.carry(.play, by: 1)
        #expect(l.slot(of: .play) == .bottomRight)
        l.carry(.back, by: -1)
        #expect(l.slot(of: .back) == .bottomRight)
    }

    @Test func everyPlaceHasRoomForItsUsual() {
        for style in PlayerLayout.Style.allCases {
            for slot in PlayerLayout.Slot.allCases { #expect(PlayerLayout.standard(style)[slot].count <= slot.room, "\(style) \(slot)") }
        }
    }

    /// What is kept says "top-left", which the React edition reads too; seen it stands over the line until it is moved.
    @Test func theTitleStandsOverTheLineUntilItIsMoved() {
        for style in PlayerLayout.Style.allCases {
            var l = PlayerLayout.standard(style)
            #expect(l.titleOverLine && l.slot(of: .title) == .topLeft && l.place(of: .title) == .seekLeading)
            #expect(l.place(of: .back) == .topLeft)
            l.move(.title, to: .topRight)
            #expect(!l.titleOverLine && l.place(of: .title) == .topRight)
            l.move(.title, to: nil)
            #expect(!l.titleOverLine && l.place(of: .title) == nil)
            l.reset(.title)
            #expect(l.titleOverLine)
        }
    }
}
