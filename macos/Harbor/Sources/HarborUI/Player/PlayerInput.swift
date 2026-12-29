import AppKit
import HarborKit

/// What moves the player from outside its view: the keys, the pointer, and what becomes of the window.
/// The phone has one of its own (ios/Sources/HarborPhone/Pages/Player/PlayerInput.swift).
@MainActor
final class PlayerInput {
    private let keys = KeyWatch()
    private let wheel = WheelWatch()
    private var watchers: [NSObjectProtocol] = []
    /// What the workspace tells: another space, another app in front.
    private var around: [NSObjectProtocol] = []
    /// Paused because the window was put away, so it goes on when it is back.
    fileprivate var pausedAway = false
    fileprivate var pointerIn = false

    func start(_ model: PlayerModel) {
        keys.start { [weak model] in model?.key($0) ?? false }
        wheel.start(model)
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (PlayerModel) -> Void) {
            watchers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak model] _ in
                MainActor.assumeIsolated { if let model { act(model) } }
            })
        }
        on(NSWindow.didChangeScreenNotification) { $0.showColors(); $0.settlePeak() }
        on(NSApplication.didChangeScreenParametersNotification) { $0.showColors(); $0.settlePeak() }
        on(NSWindow.didMiniaturizeNotification) { $0.away("pauseMinimized") }
        on(NSApplication.didResignActiveNotification) { m in
            m.away("pauseUnfocused")
            // Behind another app the film stands alone, and still does on the way back.
            if !m.awaitingFrame, m.controlsMayGo { m.controlsShown = false }
        }
        let spaces = NSWorkspace.shared.notificationCenter
        around.append(spaces.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak model] _ in
            MainActor.assumeIsolated {
                guard let model, let window = PlayerModel.window else { return }
                if window.isOnActiveSpace { if NSApp.isActive { model.pip.harborBack() } } else { model.pip.harborLeft() }
            }
        })
        around.append(spaces.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak model] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let model, let app, app != .current { model.pip.harborLeft(for: app) } }
        })
        on(NSApplication.didBecomeActiveNotification) { $0.pip.harborBack() }
        on(NSApplication.didBecomeActiveNotification) { m in if !m.controlsShown, !m.state.paused { PlayerModel.hidePointer() } }
        on(NSWindow.didDeminiaturizeNotification) { $0.back() }
        on(NSApplication.didBecomeActiveNotification) { if NSApp.windows.allSatisfy({ !$0.isMiniaturized }) { $0.back() } }
    }

    /// How many seconds the controls stay after the last thing done.
    static func controlsStay(paused: Bool) -> Double { paused ? 4.5 : 1.8 }

    func tick(_ model: PlayerModel, at now: Date) { model.pointerLeft() }

    func stop() {
        watchers.forEach { NotificationCenter.default.removeObserver($0) }
        watchers = []
        around.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        around = []
        keys.stop()
        wheel.stop()
    }
}

extension PlayerModel {
    /// Not where the film is still to be seen, on a television or in its small window, and not for
    /// everyone else in a watch party.
    fileprivate func away(_ setting: String) {
        guard app?.flag(setting) == true, !resting, !closed, !pip.on, !cast.active, room?.inRoom != true else { return }
        input.pausedAway = true
        rest()
    }

    fileprivate func back() {
        guard input.pausedAway else { return }
        input.pausedAway = false
        run()
    }

    /// Moved over the player. Whether the arrow itself is there is remembered, so its leaving is noticed.
    func pointerMoved() {
        input.pointerIn = Self.window?.frame.contains(NSEvent.mouseLocation) == true
        activity()
    }

    /// The pointer is off the window: nobody is reaching for a control.
    func pointerLeft() {
        guard input.pointerIn, Self.window?.frame.contains(NSEvent.mouseLocation) == false else { return }
        input.pointerIn = false
        if controlsShown, !state.paused, controlsMayGo, !tools.drawing { controlsShown = false }
    }
}
