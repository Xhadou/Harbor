import Foundation

/// The settings a profile was on before it got its own (settings-recover-row.tsx, applyLegacyToActive):
/// the shared ones are still there, and can be brought back over its own.
public struct SettingsRecovery: Sendable {
    let writer: SettingsWriter
    /// The keys whose difference says something was lost.
    static let telling = ["rdKey", "tbKey", "adKey", "pmKey", "dlKey", "tmdbKey", "rpdbKey"]

    public init(_ writer: SettingsWriter) { self.writer = writer }

    /// The shared settings' keeper, for a profile that has its own.
    static func source(of id: String, among list: [Profile]) -> String? {
        guard list.first(where: { $0.syncId == id })?.settingsLinked == false else { return nil }
        return (list.first { $0.isPrimary && $0.syncId != id && $0.settingsLinked } ?? list.first { $0.syncId != id && $0.settingsLinked })?.syncId
    }

    /// `using`: the key the profile uses for a service, its own or the primary's.
    public func isOffered(to id: String, among list: [Profile], using: @Sendable (String) async -> String?) async -> Bool {
        guard let from = Self.source(of: id, among: list) else { return false }
        for key in Self.telling {
            if (await writer.vault.sealedSetting(from, key))?.nilIfBlank != (await using(key))?.nilIfBlank { return true }
        }
        return false
    }

    /// Every setting and key as the shared ones have them; false when not all of it was saved.
    public func recover(_ id: String, among list: [Profile]) async -> Bool {
        guard let from = Self.source(of: id, among: list), let shared = await writer.profiles.read(from), let own = await writer.profiles.read(id) else { return false }
        var changes: [String: JSON?] = [:]
        for (k, _) in own where SettingScope.of(k) == .synced && shared[k] == nil { changes[k] = .some(nil) }
        for (k, v) in shared where own[k] != v { changes[k] = .some(v) }
        var ok = changes.isEmpty ? true : await writer.profiles.write(id, changes)
        for field in keyFields {
            let theirs = await writer.vault.sealedSetting(from, field)
            if theirs != (await writer.vault.sealedSetting(id, field)) { ok = ((try? await writer.vault.writeSealedSetting(id, field, theirs)) ?? false) && ok }
        }
        if ok { writer.device.fork(id) }
        return ok
    }
}
