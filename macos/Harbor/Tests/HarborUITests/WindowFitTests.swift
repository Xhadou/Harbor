import AppKit
import Testing
@testable import HarborUI

@MainActor
@Suite struct WindowFitTests {
    /// The system lays the title bar out again on its own, and puts the lights at the top of a bar this tall.
    @Test func lightsReturnToTheirLine() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        let lights = TrafficLights(window: window), close = try #require(window.standardWindowButton(.closeButton))
        func fromTop() -> CGFloat { window.frame.height - close.convert(close.bounds, to: nil).midY }
        #expect(!lights.isDisplaced && fromTop() == TrafficLights.center)

        close.setFrameOrigin(NSPoint(x: TrafficLights.x, y: 23))
        #expect(lights.isDisplaced)
        lights.restore()
        #expect(!lights.isDisplaced && fromTop() == TrafficLights.center && close.frame.origin.x == TrafficLights.x)
    }

    /// While an edge is dragged the system puts them back in the corner at every step: each time they
    /// return at once, before the step is drawn, however many steps there are.
    @Test func aDragNeverShowsThemElsewhere() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        let lights = TrafficLights(window: window), close = try #require(window.standardWindowButton(.closeButton))
        lights.dragged = { true }
        for step in 0..<20 {
            close.setFrameOrigin(NSPoint(x: 7, y: 3))
            #expect(!lights.isDisplaced, "step \(step)")
        }
    }
}
