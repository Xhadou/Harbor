import Foundation

/// One change made in Settings, put where the current app keeps each of its fields.
public struct SettingsWriter: Sendable {
    let vault: Vault
    let profiles: ProfileSettingsStore
    let device: DeviceSettings

    public init(vault: Vault, profiles: ProfileSettingsStore, device: DeviceSettings) {
        self.vault = vault
        self.profiles = profiles
        self.device = device
    }

    /// Puts `id` on the shared settings, which its document then follows, or on its own, which start as they were.
    public func link(_ id: String, _ on: Bool, among list: [Profile]) async {
        guard on else { return device.fork(id) }
        guard let from = list.first(where: { $0.syncId != id && $0.settingsLinked })?.syncId, let shared = await profiles.read(from) else { return }
        var changes: [String: JSON?] = [:]
        for (k, v) in shared { changes[k] = .some(v) }
        _ = await profiles.write(id, changes)
    }

    /// Saves `changes` made in `id`'s Settings: this Mac's fields here, keys sealed in that
    /// profile's own vault, and the rest in its settings document and in those of the profiles it
    /// shares settings with. Another section's fields and an old build's are never touched here.
    /// False when a part couldn't be saved.
    public func write(_ changes: [String: JSON?], for id: String, among list: [Profile]) async -> Bool {
        var parts: [SettingScope: [String: JSON?]] = [:]
        for (k, v) in changes { parts[SettingScope.of(k), default: [:]][k] = v }
        if let mine = parts[.device] { device.write(mine, deviceSettingsOwner(list, of: id)) }
        var ok = true
        for (field, value) in parts[.sealed] ?? [:] {
            ok = ((try? await vault.writeSealedSetting(id, field, value?.text)) ?? false) && ok
        }
        if let plain = parts[.synced] {
            for (i, to) in settingsSharers(list, of: id).enumerated() {
                let saved = await profiles.write(to, plain)
                if i == 0 { ok = saved && ok }
            }
        }
        return ok
    }
}
