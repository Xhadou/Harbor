import AppKit
import SwiftUI
import Testing
@testable import HarborUI

/// The module's own Button has to be SwiftUI's in everything but its sound.
@MainActor
@Suite struct ButtonTests {
    private func pressed(_ key: String, _ code: UInt16, _ view: (@escaping () -> Void) -> AnyView) -> Int {
        var n = 0
        let host = NSHostingView(rootView: view { n += 1 })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.1)
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
        _ = window.performKeyEquivalent(with: event)
        RunLoop.main.run(until: .now + 0.05)
        window.contentView = nil
        window.close()
        return n
    }

    @Test func shortcutsReachIt() {
        #expect(pressed("\r", 36) { go in AnyView(Button("Go", action: go).keyboardShortcut(.defaultAction)) } == 1)
        #expect(pressed("\u{1b}", 53) { go in AnyView(Button("Go", action: go).buttonStyle(.setting).keyboardShortcut(.cancelAction)) } == 1)
        #expect(pressed("\r", 36) { go in AnyView(Button("Go", action: go).keyboardShortcut(.defaultAction).disabled(true)) } == 0)
    }

    @Test func soundsAreOffUnlessChosen() {
        let desk = SoundDesk.shared
        desk.follow(nil)
        #expect(desk.style == nil)
        desk.follow(["soundTheme": "none"])
        #expect(desk.style == nil)
        desk.follow(["soundTheme": "glass"])
        #expect(desk.style == .glass)
        desk.follow(nil)
        #expect(desk.style == nil)
    }
}
