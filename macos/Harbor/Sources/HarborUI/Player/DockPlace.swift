import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// Where the player is when it doesn't fill the window: small, over the page that is browsed
/// (sports/dock-controls.tsx, use-dock-drag.ts). The film itself is the same one, playing on.
@MainActor
@Observable
final class PlayerDock {
    /// Kept after the player closed, so that what fades away stays where it is.
    fileprivate(set) var on = false
    /// Only the sound: the picture is folded away.
    var small = false
    /// How far it was carried from its corner.
    var moved = CGSize.zero
    /// The pointer is on the volume, which takes the wheel.
    @ObservationIgnored var overSound = false
}

/// The measures of the small player.
enum DockFit {
    static let head: CGFloat = 54, foot: CGFloat = 50, width: CGFloat = 440, inset: CGFloat = 20, edge: CGFloat = 8, radius: CGFloat = 14

    static func film(in room: CGSize) -> CGFloat { (min(width, room.width - inset * 2) * 9 / 16).rounded() }
    static func size(in room: CGSize, small: Bool) -> CGSize {
        CGSize(width: min(width, room.width - inset * 2), height: head + foot + (small ? 0 : film(in: room)))
    }
    /// Its top left corner: the bottom right of the window, or where it was carried to, never past an edge.
    static func origin(in room: CGSize, _ size: CGSize, moved: CGSize) -> CGPoint {
        CGPoint(x: min(max(room.width - size.width - inset + moved.width, edge), max(edge, room.width - size.width - edge)),
                y: min(max(room.height - size.height - inset + moved.height, edge), max(edge, room.height - size.height - edge)))
    }
    /// What it was carried by, as far as it could go: a pointer past the edge doesn't have to come all the way back.
    static func held(in room: CGSize, _ size: CGSize, moved: CGSize) -> CGSize {
        let o = origin(in: room, size, moved: moved)
        return CGSize(width: o.x - (room.width - size.width - inset), height: o.y - (room.height - size.height - inset))
    }
}

extension AppModel {
    /// The player is small and the page behind it is there to browse.
    var docked: Bool { sideDock.on && playback != nil }

    /// Called as the player opens.
    func place(docked: Bool) {
        sideDock.on = docked; sideDock.small = false; sideDock.overSound = false
        playingAside = docked
    }

    /// The small player fills the window.
    func expandPlayer(fullScreen: Bool = false) {
        guard docked else { return }
        withAnimation(Motion.pick(.easeInOut(duration: 0.42), reduce: reduceMotion)) { sideDock.on = false; sideDock.small = false; playingAside = false }
        guard fullScreen, !PlayerModel.isFullScreen else { return }
        // A window that goes full screen while its content still grows would tear.
        Task { try? await Task.sleep(for: .milliseconds(460)); FullScreen.shared.toggle() }
    }
}
