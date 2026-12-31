import AppKit
import SwiftUI
import Testing
@testable import HarborKit
@testable import HarborUI

/// All of a button takes the press, not only the words on it.
@MainActor
@Suite struct PressTests {
    private func pressed(_ at: [CGPoint], _ view: (@escaping () -> Void) -> AnyView) -> Int {
        var n = 0
        let host = NSHostingView(rootView: view { n += 1 })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Only a window that is up hears a press; this one stands where nobody sees it.
        window.alphaValue = 0
        window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.2)
        for p in at {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x, y: 500 - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                RunLoop.main.run(until: .now + 0.05)
            }
        }
        window.contentView = nil
        window.close()
        return n
    }

    @Test func cancelTakesAPressAnywhereOnIt() {
        // It is some 110 wide and 40 tall, in the corner.
        let margin = FilmStage<EmptyView>.Places.margin, y = 500 - margin - 20, x = 800 - margin - 55
        let places = [CGPoint(x: x, y: y), CGPoint(x: x - 42, y: y), CGPoint(x: x + 42, y: y), CGPoint(x: x, y: y - 16), CGPoint(x: x, y: y + 16)]
        let title = TitleRef(id: "tt1", type: "movie", name: "Film")
        for p in places {
            #expect(pressed([p]) { go in AnyView(FilmStage(title: title, art: nil, line: nil, alive: false, cancel: ("Cancel", go)) { EmptyView() }.frame(width: 800, height: 500)) } == 1, "at \(p)")
        }
    }
}
