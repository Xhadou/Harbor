import HarborEngine
import HarborKit

extension PlayerLayout.Control {
    /// Something happens when it is pressed.
    var steered: Bool { ![.title, .clock, .elapsed, .remaining].contains(self) }
}

/// The arrow keys on the player's own controls (Settings › Shortcuts › Behavior).
extension PlayerModel {
    var steersPlayer: Bool { app?.flag("tvNavigation") == true && app?.flag("playerTvNavigation") == true && !kid }
    /// The keys stand on a control, so Space and Return are its.
    var steering: Bool { steersPlayer && controlsShown && spots.lit != nil }

    /// True when the key moved from one control to another, or pressed one.
    func steer(_ k: KeyStroke) -> Bool {
        guard steersPlayer, !tools.locked, !k.ctrl, !k.alt, !k.meta, !k.shift, !tools.episodes, !tools.editing else { return false }
        if tools.panel == nil { panelSpots.set(nil) }
        let keys = tools.panel == nil ? spots : panelSpots
        let ways = ["ArrowLeft": (-1, 0), "ArrowRight": (1, 0), "ArrowUp": (0, -1), "ArrowDown": (0, 1)]
        if let (dx, dy) = ways[k.key] {
            // Unseen, they start at Play again; the first key only brings them back.
            if !controlsShown { spots.set(nil) }
            keys.move(dx: dx, dy: dy, start: tools.panel == nil ? PlayerLayout.Control.play.rawValue : nil)
            activity()
            return true
        }
        guard k.key == "Space" || k.key == "Enter", controlsShown, keys.press() else { return false }
        activity()
        return true
    }

    /// Stops and starts Harbor's own streaming server, and takes up the film again where that came from it.
    func restartServer() {
        guard !restarting, let app else { return }
        restarting = true
        tools.tell(tr("Restarting the streaming server…"))
        Task {
            defer { restarting = false }
            guard let engine = app.extras.engine(), (try? await engine.casting.startServer()) != nil else { return tools.tell(tr("Couldn't restart the streaming server.")) }
            let swarm = opened?.torrent != nil
            if swarm, (try? await engine.torrents.restart()) == nil { return tools.tell(tr("Couldn't restart the streaming server.")) }
            var up = false
            for _ in 0..<40 where !up {
                up = (try? await engine.casting.serverStatus())?.running == true
                if !up { try? await Task.sleep(for: .milliseconds(250)) }
            }
            guard !closed else { return }
            guard up else { return tools.tell(tr("The streaming server didn't come back up.")) }
            if swarm || opened?.proxy != nil { retry() } else { tools.tell(tr("Streaming server restarted.")) }
        }
    }
}
