import Foundation

/// The settings that belong to this Mac, kept here under the current app's names and never sent:
/// one document for the profiles on the shared settings and one for each on its own, as the current
/// app keeps them (settings/profile-store.ts). Fields this build doesn't know stay as they are.
public struct DeviceSettings: Sendable {
    private let store: Store
    static let key = "settings.thisMac"

    public init(store: Store) { self.store = store }

    /// `owner`: a profile on settings of its own, nil for the shared ones. One without a document
    /// yet uses the shared one.
    public func document(_ owner: String? = nil) -> JSON.Object {
        owner.flatMap { read(Self.key(for: $0)) } ?? read(Self.key) ?? JSON.Object()
    }

    public func write(_ changes: [String: JSON?], _ owner: String? = nil) {
        store.set(JSON.object(applied(document(owner), changes)).serialized, for: Self.key(for: owner))
    }

    /// A profile that leaves the shared settings goes on from them, or from those of `other`.
    public func fork(_ owner: String, from other: String? = nil) {
        store.set(JSON.object(document(other)).serialized, for: Self.key(for: owner))
    }

    public func forget(_ owner: String) { store.remove(Self.key(for: owner)) }

    private static func key(for owner: String?) -> String { owner.map { "\(key).\($0)" } ?? key }

    private func read(_ key: String) -> JSON.Object? { store.string(key).flatMap { try? JSON(parsing: $0) }?.object }
}

/// What the player and the screens read: the profile's document over nothing, with this Mac's
/// fields put beside it. The two never hold the same field, so neither hides the other.
public func effectiveSettings(profile: JSON.Object?, device: JSON.Object) -> JSON.Object {
    var out = profile ?? macDefaultSettings
    for (k, v) in device where SettingScope.of(k) == .device { out[k] = v }
    return out
}

/// Whose device settings `id` uses: its own, or nil for the shared ones.
public func deviceSettingsOwner(_ profiles: [Profile], of id: String) -> String? {
    profiles.first { $0.syncId == id }?.settingsLinked == false ? id : nil
}

/// The profiles whose document changes with `id`'s: a profile on the shared settings shares them
/// with every other one that is (settings/profile-store.ts), one on its own has only its own.
public func settingsSharers(_ profiles: [Profile], of id: String) -> [String] {
    guard profiles.first(where: { $0.syncId == id })?.settingsLinked ?? false else { return [id] }
    return [id] + profiles.filter { $0.syncId != id && $0.settingsLinked }.map(\.syncId)
}
