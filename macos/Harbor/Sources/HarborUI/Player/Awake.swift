import Foundation

/// A Mac that stays awake while a film runs.
@MainActor
final class Awake {
    private var awake: NSObjectProtocol?
    private var lit = true

    func keep(_ on: Bool, display: Bool = true) {
        if on, awake != nil, display != lit { keep(false) }
        if on, awake == nil {
            lit = display
            awake = ProcessInfo.processInfo.beginActivity(options: display ? [.idleDisplaySleepDisabled, .idleSystemSleepDisabled, .userInitiated] : [.idleSystemSleepDisabled, .userInitiated],
                                                          reason: "Harbor playback")
        } else if !on, let held = awake {
            ProcessInfo.processInfo.endActivity(held)
            awake = nil
        }
    }
}
