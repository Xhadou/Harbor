import AppKit
import SwiftUI
import Testing
@testable import HarborUI

/// Where the small player stands over the page (use-dock-drag.ts).
struct PlayerDockTests {
    private let room = CGSize(width: 1200, height: 800)

    @Test func itBeginsInTheCorner() {
        let s = DockFit.size(in: room, small: false), o = DockFit.origin(in: room, s, moved: .zero)
        #expect(s.width == 440 && DockFit.film(in: room) == 248)
        #expect(o == CGPoint(x: 1200 - 440 - 20, y: 800 - s.height - 20))
    }

    @Test func itNeverLeavesTheWindow() {
        let s = DockFit.size(in: room, small: false)
        #expect(DockFit.origin(in: room, s, moved: CGSize(width: -5000, height: -5000)) == CGPoint(x: 8, y: 8))
        #expect(DockFit.origin(in: room, s, moved: CGSize(width: 5000, height: 5000)) == CGPoint(x: 1200 - 440 - 8, y: 800 - s.height - 8))
    }

    @Test func whatWentPastTheEdgeIsForgotten() {
        let s = DockFit.size(in: room, small: false), held = DockFit.held(in: room, s, moved: CGSize(width: -5000, height: 0))
        #expect(DockFit.origin(in: room, s, moved: CGSize(width: held.width + 30, height: 0)).x == 38)
    }

    @Test func aNarrowWindowStillHasRoom() {
        let tight = CGSize(width: 400, height: 420), s = DockFit.size(in: tight, small: false)
        #expect(s.width == 360)
        #expect(DockFit.origin(in: tight, s, moved: .zero).x == 20)
    }

    @Test func foldedAwayItIsOnlyItsBars() { #expect(DockFit.size(in: room, small: true).height == DockFit.head + DockFit.foot) }

    /// A film that kept the size of full screen was cut off on every side in its window.
    @MainActor @Test func theFilmShrinksWithItsWindowAsItGrows() {
        final class Seen { var size = CGSize.zero }
        let seen = Seen(), dock = PlayerDock()
        let host = NSHostingView(rootView: PlayerPlace(dock: dock) { _ in Color.black.onGeometryChange(for: CGSize.self) { $0.size } action: { seen.size = $0 } }.frame(minWidth: 640, minHeight: 480))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host.sizingOptions = []
        window.contentView = host
        for size in [CGSize(width: 1100, height: 700), CGSize(width: 1470, height: 923), CGSize(width: 1100, height: 700), CGSize(width: 700, height: 600)] {
            window.setContentSize(size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.1)
            #expect(seen.size == size)
        }
        window.contentView = nil
        window.close()
    }
}
