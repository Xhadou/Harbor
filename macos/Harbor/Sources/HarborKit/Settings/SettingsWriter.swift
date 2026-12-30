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

    /// Puts `id` on the shared settings or on its own; either way it starts from the shared ones.
    public func link(_ id: String, _ on: Bool, among list: [Profile]) async {
        if !on { device.fork(id) }
        guard let from = list.first(where: { $0.syncId != id && $0.settingsLinked })?.syncId, let shared = await profiles.read(from) else { return }
        var changes: [String: JSON?] = [:]
        for (k, v) in shared { changes[k] = .some(v) }
        _ = await profiles.write(id, changes)
    }

    /// `to`, on settings of its own by now, gets a copy of what `from` uses, and nothing of what it had.
    public func copy(from: String, to: String, among list: [Profile]) async -> Bool {
        device.fork(to, from: deviceSettingsOwner(list, of: from))
        guard let theirs = await profiles.read(from) else { return true }
        var changes: [String: JSON?] = [:]
        for (k, _) in await profiles.read(to) ?? JSON.Object() { changes[k] = .some(nil) }
        for (k, v) in theirs { changes[k] = .some(v) }
        return await profiles.write(to, changes)
    }

    /// Saves `changes` made in `id`'s Settings: this Mac's fields here, keys sealed in that
    /// profile's own vault, and the rest in its settings document and in those of the profiles it
    /// shares settings with, the streaming services in their own section. The other sections' fields
    /// and an old build's are never touched here.
    /// False when a part couldn't be saved.
    public func write(_ changes: [String: JSON?], for id: String, among list: [Profile]) async -> Bool {
        var parts: [SettingScope: [String: JSON?]] = [:]
        for (k, v) in changes { parts[SettingScope.of(k), default: [:]][k] = v }
        if let mine = parts[.device] { device.write(mine, deviceSettingsOwner(list, of: id)) }
        var ok = true
        for (field, value) in parts[.sealed] ?? [:] {
            ok = ((try? await vault.writeSealedSetting(id, field, value?.text)) ?? false) && ok
        }
        if let ticked = changes["streaming"]??.object {
            func left(_ ids: [String]) async -> [String] {
                var out: [String] = []
                for to in ids where !((try? await vault.writeServices(to, ticked)) ?? false) { out.append(to) }
                return out
            }
            // What didn't get through is tried once more.
            ok = await !left(left(settingsSharers(list, of: id))).contains(id) && ok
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
