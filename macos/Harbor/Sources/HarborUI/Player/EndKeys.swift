import AppKit
import HarborKit

/// The pointer and the keys while "More like this" is up.
extension EndDesk {
    static var pointerNow: CGPoint { NSEvent.mouseLocation }
    static var cardPixels: Int { ImageCache.bucket(EndPlaces(PlayerModel.window?.pageSize ?? CGSize(width: 1440, height: 900)).card * 2) }

    var pointerMoved: Bool {
        #if HARBOR_DRIVE
        true
        #else
        NSEvent.mouseLocation != pointer
        #endif
    }

    /// Every key is its own while it is up.
    func key(_ e: NSEvent, _ stroke: KeyStroke, _ m: PlayerModel) -> Bool {
        if e.modifierFlags.contains(.command) { return false }
        guard e.type == .keyDown else { return true }
        let turned = Words.current.language == "ar"
        let side = stroke.key == "ArrowRight" ? (turned ? -1 : 1) : stroke.key == "ArrowLeft" ? (turned ? 1 : -1) : 0
        let press = (stroke.key == "Enter" || stroke.key == "Space") && !e.isARepeat
        if stroke.key == "Escape" {
            if zone != .cards { to(.cards) } else if mode == .full { close(m) } else { dismiss(m) }
            return true
        }
        guard side != 0 || press || stroke.key == "ArrowUp" || stroke.key == "ArrowDown" else {
            if m.hotkeys.action(for: stroke) == .fullScreen, !e.isARepeat { FullScreen.shared.toggle() }
            return true
        }
        touch()
        switch zone {
        case .cards:
            if side != 0 { focus(focused + side, m) }
            else if press { if let title { play(title, m) } }
            else if stroke.key == "ArrowUp" { if title != nil { to(.words) } }
            else { to(mode == .shrink ? .film : .buttons) }
        case .words:
            if side != 0 { to(.words, side > 0 ? 1 : 0) }
            else if stroke.key == "ArrowDown" { to(.cards) }
            else if press, let title { button == 0 ? play(title, m) : info(title, m) }
        case .film:
            if press { dismiss(m) } else if side > 0 { to(.buttons) } else if side < 0 || stroke.key == "ArrowUp" { to(.cards) }
        case .buttons:
            if press { mode == .shrink && button == 0 ? dismiss(m) : close(m) }
            else if side > 0 { to(.buttons, mode == .shrink ? 1 : 0) }
            else if side < 0 { if button > 0 { to(.buttons) } else { to(mode == .shrink ? .film : .cards) } }
            else if stroke.key == "ArrowUp" { to(.cards) }
        }
        return true
    }
}
