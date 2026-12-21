import HarborKit

extension AppModel {
    /// Keeps choices made in the player: shown at once, and saved with the profile's settings, or on
    /// this Mac where they are about its files (a folder of shaders means nothing elsewhere).
    func remember(_ changes: [String: JSON?]) {
        settings = applied(settings ?? macDefaultSettings, changes)
        let shared = changes.filter { macDefaultSettings[$0.key] != nil }
        let here = changes.filter { macDefaultSettings[$0.key] == nil }
        if !here.isEmpty { store.set(JSON.object(applied(deviceChoices, here)).serialized, for: Self.deviceKey) }
        guard !shared.isEmpty, let id = active?.syncId else { return }
        Task { _ = await profileSettings.write(id, shared) }
    }

    func remember(_ key: String, _ value: JSON?) { remember([key: value]) }

    func withDevice(_ s: JSON.Object?) -> JSON.Object? {
        let here = deviceChoices
        return here.isEmpty ? s : (s ?? macDefaultSettings).merging(here)
    }

    private static let deviceKey = "player.device"
    private var deviceChoices: JSON.Object { store.string(Self.deviceKey).flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object() }
}
