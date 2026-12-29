#if HARBOR_DRIVE
import AppKit
import HarborKit
import UserNotifications

/// Presses and clicks for test builds, read from the file named in `HARBOR_DEV_DRIVE`, so a copy can
/// be driven without being in front. Only compiled with `HARBOR_DRIVE=1 build-app.sh`.
/// Lines: `click x y [count]`, `right x y`, `move x y`, `drag x y x2 y2`, `press x y x2 y2` and `release x y`, `scroll x y dy`, `key code[:shift,cmd,ctrl,alt]`,
/// `point row n` (the pointer over that row's card, `point` alone off them all; `point` with one number says the rows into <file>.menu), `step dx dy` (an arrow key), `clear` and `press-card` (Delete and Return on that card), `text words`, `open address or path`, `wait ms`; points from the window's top left.
@MainActor
enum DevDrive {
    static let moved = Notification.Name("harbor.drive.moved"), pin = Notification.Name("harbor.drive.pin")
    private static var read = 0
    /// The page of cards last shown: a window behind others isn't told where the pointer is.
    static weak var cards: CardNav?
    static weak var film: PlayerModel?

    static func start() {
        guard let path = HarborEnvironment.current["HARBOR_DEV_DRIVE"] else { return }
        pretendFront()
        Task {
            while true {
                if let all = try? String(contentsOfFile: path, encoding: .utf8) {
                    let lines = all.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
                    if lines.count < read { read = 0 }
                    for l in lines.dropFirst(read) { read += 1; await run(l.split(separator: " ").map(String.init)) }
                }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    /// Several test apps can't all be in front: this one answers as if it were.
    private static func pretendFront() {
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        for (c, name): (AnyClass, String) in [(NSApplication.self, "isActive"), (NSWindow.self, "isKeyWindow"), (NSWindow.self, "isMainWindow")] {
            if let m = class_getInstanceMethod(c, Selector(name)) { method_setImplementation(m, imp_implementationWithBlock(yes)) }
        }
        let key: @convention(block) (AnyObject) -> NSWindow? = { _ in MainActor.assumeIsolated { window } }
        if let m = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.keyWindow)) { method_setImplementation(m, imp_implementationWithBlock(key)) }
    }

    private static func run(_ w: [String]) async {
        guard let what = w.first else { return }
        let n = w.dropFirst().compactMap(Double.init)
        switch what {
        case "wait": try? await Task.sleep(for: .milliseconds(Int(n.first ?? 0)))
        case "click" where n.count >= 2:
            for i in 1...Int(n.count > 2 ? n[2] : 1) { mouse(.leftMouseDown, n[0], n[1], i); await pause(); mouse(.leftMouseUp, n[0], n[1], i) }
        case "press" where n.count >= 4: mouse(.leftMouseDown, n[0], n[1]); await pause(); mouse(.leftMouseDragged, n[2], n[3])
        case "release" where n.count >= 2: mouse(.leftMouseUp, n[0], n[1])
        case "right" where n.count >= 2: mouse(.rightMouseDown, n[0], n[1]); await pause(); mouse(.rightMouseUp, n[0], n[1])
        case "move" where n.count >= 2: mouse(.mouseMoved, n[0], n[1])
        case "swipe" where n.count >= 4:
            // Two fingers on a trackpad: laid down, moved in ten steps, lifted.
            // The first already says which way it goes, as a trackpad's does: that is what decides who scrolls.
            for i in 0...11 { wheel(n[0], n[1], i > 9 ? 0 : n[2] / 10, i > 9 ? 0 : n[3] / 10, phase: i == 0 ? 1 : i == 11 ? 4 : 2); await pause() }
        case "button" where n.count >= 3: other(Int(n[0]), n[1], n[2])
        case "hover" where n.count >= 2: hover(n[0], n[1])
        case "point":
            guard let cards else { return }
            let all = cards.lines()
            if w.count == 2 { try? all.map { "\($0.row) \($0.items.count)" }.joined(separator: "\n").write(toFile: (HarborEnvironment.current["HARBOR_DEV_DRIVE"] ?? "") + ".menu", atomically: true, encoding: .utf8); return }
            let row = w.count > 2 ? all.first { $0.row == w[1] } : nil, i = Int(n.last ?? 0)
            cards.point(row.flatMap { $0.items.indices.contains(i) ? CardID(row: $0.row, item: $0.items[i]) : nil })
        case "clear": _ = cards?.clear()
        case "pip": film?.togglePictureInPicture()
        case "press-card": _ = cards?.press()
        case "step" where n.count >= 2: cards?.move(dx: Int(n[0]), dy: Int(n[1]))
        case "drag" where n.count >= 4:
            mouse(.leftMouseDown, n[0], n[1])
            for i in 1...12 { await pause(); let t = Double(i) / 12; mouse(.leftMouseDragged, n[0] + (n[2] - n[0]) * t, n[1] + (n[3] - n[1]) * t) }
            await pause(); mouse(.leftMouseUp, n[2], n[3])
        case "scroll" where n.count >= 3:
            guard let window, let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(n[2]), wheel2: 0, wheel3: 0) else { return }
            e.location = CGPoint(x: window.frame.minX + n[0], y: (NSScreen.screens.first?.frame.height ?? 0) - window.frame.maxY + n[1])
            #if DEBUG
            // Named by its window and its place in it, so monitors and lists see it as they would a real one.
            if let put = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") {
                e.setIntegerValueField(CGEventField(rawValue: 51)!, value: Int64(window.windowNumber))
                unsafeBitCast(put, to: (@convention(c) (CGEvent, CGPoint) -> Void).self)(e, CGPoint(x: n[0], y: n[1]))
            }
            #endif
            guard let e = NSEvent(cgEvent: e) else { return }
            if e.windowNumber != 0 { return NSApp.sendEvent(e) }
            toScroller(e, n[0], n[1])
        case "drop" where w.count >= 4:
            // A file from Finder, let go at a place in the window.
            guard let window, let top = window.contentView?.superview else { return }
            let info = DroppedFile(w.dropFirst(3).joined(separator: " "), CGPoint(x: n[0], y: window.frame.height - n[1]), window)
            var all: [NSView] = [], next = [top]
            while let v = next.popLast() { all.append(v); next += v.subviews }
            for v in all.reversed() where !v.registeredDraggedTypes.isEmpty && v.convert(v.bounds, to: nil).contains(info.draggingLocation) {
                guard !v.draggingEntered(info).isEmpty else { continue }
                _ = v.draggingUpdated(info)
                if v.prepareForDragOperation(info), v.performDragOperation(info) { v.concludeDragOperation(info); break }
            }
        case "key":
            let parts = (w.dropFirst().first ?? "").split(separator: ":"), mods = parts.dropFirst().first ?? ""
            guard let code = parts.first.flatMap({ UInt16($0) }) else { return }
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
                var f = CGEventFlags()
                for (name, flag) in [("shift", CGEventFlags.maskShift), ("cmd", .maskCommand), ("ctrl", .maskControl), ("alt", .maskAlternate)] where mods.contains(name) { f.insert(flag) }
                e.flags = f
                guard let k = NSEvent(cgEvent: e) else { continue }
                // A posted event finds no window once a sheet has been up; the menu bar's shortcuts still need one.
                guard let to = window?.attachedSheet ?? window, !f.contains(.maskCommand) else { NSApp.postEvent(k, atStart: false); continue }
                // Named by its window, so the app's own key monitors see it too.
                let named = NSEvent.keyEvent(with: k.type, location: .zero, modifierFlags: k.modifierFlags, timestamp: k.timestamp, windowNumber: to.windowNumber, context: nil,
                                             characters: k.characters ?? "", charactersIgnoringModifiers: k.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: code)
                NSApp.sendEvent(named ?? k)
            }
            await pause()
        case "open":
            // A link or a file, as macOS hands one over.
            let what = w.dropFirst().joined(separator: " ")
            if let url = what.hasPrefix("/") ? URL(filePath: what) : URL(string: what) { NSApp.delegate?.application?(NSApp, open: [url]) }
        case "dock", "menu":
            // What the Dock's menu (or the menu bar's named menu) holds, into <file>.menu; with a number, that line is chosen.
            let bar = NSApp.mainMenu?.items.compactMap(\.submenu) ?? []
            let menu = what == "dock" ? NSApp.delegate?.applicationDockMenu?(NSApp) : bar.first { $0.title == w.dropFirst().first?.replacingOccurrences(of: "_", with: " ") }
            menu?.update()
            let items = menu?.items ?? []
            let lines = items.enumerated().map { i, m in "\(i) \(m.isSeparatorItem ? "---" : m.title) [\(m.isEnabled ? "on" : "off")] \(m.keyEquivalentModifierMask.rawValue >> 17) \(m.keyEquivalent)" }
            let names = what == "menu" && menu == nil ? bar.map(\.title) : lines
            try? names.joined(separator: "\n").write(toFile: (HarborEnvironment.current["HARBOR_DEV_DRIVE"] ?? "") + ".menu", atomically: true, encoding: .utf8)
            if let i = n.last.map(Int.init), items.indices.contains(i), let a = items[i].action { NSApp.sendAction(a, to: items[i].target, from: items[i]) }
        case "notices":
            // What Harbor has put in Notification Center, into <file>.menu, and out of it again.
            let center = UNUserNotificationCenter.current()
            let all = await center.deliveredNotifications().map { "\($0.request.content.title) | \($0.request.content.body) | \($0.request.content.userInfo["link"] ?? "")" }
            let s = await center.notificationSettings()
            try? (["status \(s.authorizationStatus.rawValue) list \(s.notificationCenterSetting.rawValue) banner \(s.alertSetting.rawValue)"] + all).joined(separator: "\n").write(toFile: (HarborEnvironment.current["HARBOR_DEV_DRIVE"] ?? "") + ".menu", atomically: true, encoding: .utf8)
            center.removeAllDeliveredNotifications()
        case "close": window?.performClose(nil)
        case "size" where n.count >= 2:
            if let w = window { w.setFrame(NSRect(x: w.frame.minX, y: w.frame.maxY - n[1], width: n[0], height: n[1]), display: true) }
        case "pin": for d in w.dropFirst().joined() { NotificationCenter.default.post(name: pin, object: String(d)); try? await Task.sleep(for: .milliseconds(260)) }
        case "text":
            ((window?.attachedSheet ?? popover ?? window)?.firstResponder as? NSTextView)?.insertText(w.dropFirst().joined(separator: " "), replacementRange: NSRange(location: NSNotFound, length: 0))
        case "edit":
            // What a key does in a field ("insertTab:", "deleteBackward:"): one in a window behind others gets no keys itself.
            ((window?.attachedSheet ?? popover ?? window)?.firstResponder as? NSTextView)?.doCommand(by: Selector(w.dropFirst().joined()))
            await pause()
        default: break
        }
    }

    private static var window: NSWindow? { NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }.max { $0.frame.width < $1.frame.width } }
    private static var popover: NSWindow? { NSApp.windows.first { $0.isVisible && $0.parent != nil && String(describing: Swift.type(of: $0)).contains("Popover") } }
    private static func pause() async { try? await Task.sleep(for: .milliseconds(16)) }

    private static func wheel(_ x: Double, _ y: Double, _ dx: Double, _ dy: Double, phase: Int64) {
        guard let window, let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { return }
        e.location = CGPoint(x: window.frame.minX + x, y: (NSScreen.screens.first?.frame.height ?? 0) - window.frame.maxY + y)
        for (field, value) in [(88, 1), (99, phase), (51, Int64(window.windowNumber))] { CGEventField(rawValue: UInt32(field)).map { e.setIntegerValueField($0, value: value) } }
        #if DEBUG
        if let put = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") { unsafeBitCast(put, to: (@convention(c) (CGEvent, CGPoint) -> Void).self)(e, CGPoint(x: x, y: y)) }
        #endif
        guard let e = NSEvent(cgEvent: e) else { return }
        if e.window != nil { return NSApp.sendEvent(e) }
        toScroller(e, x, y)
    }

    /// With another app under the point an event belongs to no window: straight to what scrolls there.
    private static func toScroller(_ e: NSEvent, _ x: Double, _ y: Double) {
        guard let window else { return }
        var v = window.contentView?.superview?.hitTest(CGPoint(x: x, y: window.frame.height - y))
        while v != nil, !(v is NSScrollView) { v = v?.superview }
        v?.scrollWheel(with: e)
    }

    /// A button of the mouse beside its two: 2 is the wheel's, 3 and 4 are at its side.
    private static func other(_ n: Int, _ x: Double, _ y: Double) {
        guard let window, let button = CGMouseButton(rawValue: UInt32(n)) else { return }
        for t in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: window.frame.minX + x, y: (NSScreen.screens.first?.frame.height ?? 0) - window.frame.maxY + y), mouseButton: button) else { continue }
            e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(n))
            for (field, value) in [(51, Int64(window.windowNumber)), (91, Int64(window.windowNumber)), (92, Int64(window.windowNumber))] { CGEventField(rawValue: UInt32(field)).map { e.setIntegerValueField($0, value: value) } }
            #if DEBUG
            if let put = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation") { unsafeBitCast(put, to: (@convention(c) (CGEvent, CGPoint) -> Void).self)(e, CGPoint(x: x, y: y)) }
            #endif
            if let e = NSEvent(cgEvent: e) { NSApp.sendEvent(e) }
        }
    }

    /// The pointer standing somewhere, told to the views themselves: a window behind others hears nothing of it.
    private static func hover(_ x: Double, _ y: Double) {
        guard let window, let top = window.contentView?.superview else { return }
        let at = CGPoint(x: x, y: window.frame.height - y)
        guard let e = NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        var next = [top]
        while let v = next.popLast() {
            next += v.subviews
            guard !v.isHiddenOrHasHiddenAncestor else { continue }
            for a in v.trackingAreas {
                guard let owner = a.owner as? NSResponder else { continue }
                let r = a.options.contains(.inVisibleRect) ? v.visibleRect : a.rect, key = ObjectIdentifier(a)
                let inside = v.convert(r, to: nil).contains(at)
                if inside, hovered.insert(key).inserted, let n = crossed(.mouseEntered, at, window, a) { owner.mouseEntered(with: n) }
                if inside, a.options.contains(.mouseMoved) { owner.mouseMoved(with: e) }
                if !inside, hovered.remove(key) != nil, let n = crossed(.mouseExited, at, window, a) { owner.mouseExited(with: n) }
            }
        }
    }

    private static var hovered: Set<ObjectIdentifier> = []
    private static func crossed(_ t: NSEvent.EventType, _ at: CGPoint, _ w: NSWindow, _ a: NSTrackingArea) -> NSEvent? {
        NSEvent.enterExitEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(a).toOpaque()), userData: nil)
    }

    private static func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double, _ count: Int = 1) {
        guard let main = window else { return }
        let spot = main.convertPoint(toScreen: CGPoint(x: x, y: main.frame.height - y))
        // A question or a popover over the window takes the click.
        let window = main.attachedSheet ?? popover.flatMap { $0.frame.contains(spot) ? $0 : nil } ?? main
        let at = window.convertPoint(fromScreen: spot)
        guard var e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) else { return }
        // Made this way it says the left button; SwiftUI's buttons would take a right click for a press.
        if type == .rightMouseDown || type == .rightMouseUp, let c = e.cgEvent {
            c.setIntegerValueField(.mouseEventButtonNumber, value: 1)
            c.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
            c.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.windowNumber))
            if let r = NSEvent(cgEvent: c), r.windowNumber == window.windowNumber { e = r }
        }
        // A click into a window behind others only brings it forward, unless its views want it.
        if type == .leftMouseDown, let hit = window.contentView?.hitTest(e.locationInWindow) {
            let yes: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
            var c: AnyClass? = Swift.type(of: hit)
            while let k = c, k != NSResponder.self {
                class_replaceMethod(k, #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(yes), "c@:@")
                c = class_getSuperclass(k)
            }
        }
        // Behind other windows nothing tells a view that the pointer moved.
        if type == .mouseMoved { NotificationCenter.default.post(name: moved, object: nil) } else { NSApp.sendEvent(e) }
    }
}

/// What a view hears of a file that is dragged over it.
@MainActor private final class DroppedFile: NSObject, @MainActor NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?
    let draggingLocation: NSPoint
    let draggingPasteboard = NSPasteboard(name: .init("app.harbor.drive"))
    let draggingSourceOperationMask: NSDragOperation = [.copy, .generic, .link, .move]
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(_ path: String, _ at: NSPoint, _ window: NSWindow) {
        draggingLocation = at
        draggingDestinationWindow = window
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects([URL(filePath: path) as NSURL])
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
#endif
