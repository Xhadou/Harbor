import HarborKit
import SwiftUI

extension AppModel {
    static func entrySound(_ syncId: String) -> String { "entrySound.\(syncId)" }

    /// The way in as `p` (lib/profile-entry.ts): its picture rushes forward from where it was pressed, light in its
    /// colours covers the window, and the app is there behind it. `.change` is the shorter cut from inside the app.
    func comeIn(_ p: Profile, from: CGRect? = nil, _ entry: ProfileEntry = .launch) {
        guard entering == nil else { return }
        let inside = phase == .main
        func arrive(_ under: ProfileEntry?) {
            if inside {
                stepOut()
                dropFilm()
                searching = false
            }
            enter(p, under: under)
        }
        guard !reduceMotion, let stage = EntryStageView.shown, stage.window?.occlusionState.contains(.visible) == true else {
            guard inside else { return arrive(nil) }
            // Unseen, as for a language read the other way: one window has to be gone before the next stands.
            Task {
                withAnimation(.easeOut(duration: 0.18)) { turning = true }
                try? await Task.sleep(for: .milliseconds(220))
                arrive(nil)
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(.easeOut(duration: 0.35)) { turning = false }
            }
            return
        }
        entering = p.syncId
        stage.play(entry, as: p, from: from, loud: store.string(Self.entrySound(p.syncId)) != "off") { [weak self] in
            guard let self else { return }
            entering = nil
            // Signed out meanwhile, or the profile is gone.
            guard phase != .signIn, profiles.contains(where: { $0.syncId == p.syncId }) else { return }
            arrive(entry)
        }
    }
}
