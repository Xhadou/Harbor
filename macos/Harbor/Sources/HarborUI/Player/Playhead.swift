import Foundation
import HarborKit
import HarborPlayer

/// Where the film is and what moves it. On a television the receiver has it, and everything the
/// viewer does goes there; else mpv does. In a watch party the viewer's moves are the room's
/// first: false says it was asked, and nothing happened here.
extension PlayerModel {
    /// Seconds into the film.
    var at: Double { cast.onScreen ? cast.position : state.position }
    var atMs: Int { Int(at * 1000) }
    var resting: Bool { cast.onScreen ? !cast.playing : state.paused }

    @discardableResult func run() -> Bool { mine(.play) { setRunning(true) } }
    @discardableResult func rest() -> Bool { mine(.pause) { setRunning(false) } }
    @discardableResult func go(to seconds: Double) -> Bool { mine(.seek, to: seconds) { move(to: seconds) } }

    @discardableResult func go(by seconds: Double) -> Bool {
        // A bar still waiting for an earlier jump would stand in this one's way.
        scrubbing = nil
        return jump(by: seconds)
    }

    /// The bar was let go: it stays there until the picture has come after it, or, no longer `free`, is dragged again.
    func settle(at seconds: Double, free: @escaping () -> Bool = { true }) {
        guard go(to: seconds) else { return scrubbing = nil }
        let hold = SeekHold(target: seconds, since: Date())
        scrubbing = seconds
        Task {
            // What mpv says in the first moment is still about the place before.
            repeat { try? await Task.sleep(for: .milliseconds(60)) } while free() && scrubbing == seconds && !hold.over(at: at, now: Date())
            if free(), scrubbing == seconds { scrubbing = nil }
        }
    }

    private func jump(by seconds: Double) -> Bool {
        mine(.seek, to: max(0, at + seconds)) { if castHasIt { move(to: at + seconds) } else { player.seek(by: seconds) } }
    }

    private func mine(_ action: RoomAction, to seconds: Double? = nil, _ work: () -> Void) -> Bool {
        if room?.wants(action, to: seconds) == .handled { return false }
        work()
        return true
    }

    private var castHasIt: Bool { cast.onScreen || cast.onSpeaker }

    func setRunning(_ on: Bool) {
        if castHasIt { on ? cast.run() : cast.rest() } else { on ? player.play() : player.pause() }
    }

    func move(to seconds: Double) {
        if castHasIt { cast.go(to: min(max(seconds, 0), state.duration ?? .infinity)) } else { player.seek(to: seconds) }
    }

    /// The viewer's speed, and on top of it the little a room asks for to keep in step.
    func applySpeed() { player.setSpeed(speed * nudge) }
}
