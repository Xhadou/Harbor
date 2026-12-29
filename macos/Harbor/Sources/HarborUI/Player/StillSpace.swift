import AppKit

/// Keeps a window where it is while macOS moves its desktops: leaving full screen takes even a window that is on
/// all of them along, half a screen to the side. In a space of its own, over the others, it stands still.
/// macOS has no public way for it; without this one the window moves as it would have.
@MainActor
final class StillSpace {
    private typealias Do = @convention(c) (Int32, CFArray) -> Int32
    private typealias Put = @convention(c) (Int32, CFArray, CFArray) -> Int32
    private struct Calls {
        let me: Int32
        let create: @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
        let level: @convention(c) (Int32, UInt64, Int32) -> Int32
        let destroy: @convention(c) (Int32, UInt64) -> Int32
        let show: Do, hide: Do, add: Put, remove: Put
    }
    private static let calls: Calls? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func call<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }
        guard let me = call("SLSMainConnectionID", (@convention(c) () -> Int32).self),
              let create = call("SLSSpaceCreate", (@convention(c) (Int32, Int32, CFDictionary?) -> UInt64).self),
              let level = call("SLSSpaceSetAbsoluteLevel", (@convention(c) (Int32, UInt64, Int32) -> Int32).self),
              let destroy = call("SLSSpaceDestroy", (@convention(c) (Int32, UInt64) -> Int32).self),
              let show = call("SLSShowSpaces", Do.self), let hide = call("SLSHideSpaces", Do.self),
              let add = call("SLSAddWindowsToSpaces", Put.self), let remove = call("SLSRemoveWindowsFromSpaces", Put.self)
        else { return nil }
        return Calls(me: me(), create: create, level: level, destroy: destroy, show: show, hide: hide, add: add, remove: remove)
    }()

    private let window: NSWindow
    private let usual: NSWindow.CollectionBehavior
    private var space: UInt64

    /// `window` has to be up already.
    init?(_ window: NSWindow) {
        guard let c = Self.calls, window.windowNumber > 0 else { return nil }
        space = c.create(c.me, 1, nil)
        guard space != 0 else { return nil }
        self.window = window
        usual = window.collectionBehavior
        _ = c.level(c.me, space, 100)
        _ = c.show(c.me, [space] as CFArray)
        _ = c.add(c.me, [window.windowNumber] as CFArray, [space] as CFArray)
    }

    /// The desktops stand again: the window is on all of them as before.
    func end() {
        guard let c = Self.calls, space != 0 else { return }
        window.collectionBehavior = usual
        if window.windowNumber > 0 { _ = c.remove(c.me, [window.windowNumber] as CFArray, [space] as CFArray) }
        _ = c.hide(c.me, [space] as CFArray)
        _ = c.destroy(c.me, space)
        space = 0
    }
}
