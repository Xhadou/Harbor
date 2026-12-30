import HarborKit
import SwiftUI

/// After a sign-in where this device doesn't have the account's key yet: without it the sealed Stremio
/// sign-in stays shut, and Stremio would be asked for again (vault-key-panel.tsx).
@MainActor
@Observable
final class KeyDesk {
    enum At { case ask, linking, typing }

    private(set) var at = At.ask
    /// What to type on the other device.
    private(set) var code: String?
    var typed = ""
    private(set) var busy = false
    private(set) var note: String?

    func turn(_ to: At, note why: String? = nil) {
        guard !busy else { return }
        if to == .typing { typed = "" }
        at = to
        withAnimation(Motion.quick) { note = why }
    }

    /// Typing takes back what was said about it.
    func touched() { if note != nil { withAnimation(Motion.quick) { note = nil } } }

    /// Waits for another device to hand the key over, for as long as its step is up. `name` is what they call this one.
    func link(_ model: AppModel, name: String = "Mac", done: () -> Void) async {
        code = nil
        switch await model.link(name: name, shown: { c in withAnimation(Motion.quick) { code = c } }) {
        case .done: done()
        case .unreachable: turn(.ask, note: tr("Couldn't reach Harbor. Check your connection and try again."))
        case .expired: turn(.ask)
        case .left: break
        }
    }

    func unlock(_ model: AppModel, done: @escaping () -> Void) {
        guard !busy, !typed.isEmpty else { return }
        busy = true
        withAnimation(Motion.quick) { note = nil }
        Task {
            defer { busy = false }
            guard await model.vault.unlockWithRecovery(typed) else { return withAnimation(Motion.quick) { note = tr("That recovery key didn't work.") } }
            await model.unlocked()
            done()
        }
    }
}
