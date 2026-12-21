import Foundation

/// The settings that belong to this Mac, whichever profile is on: kept here as one document under
/// the current app's names, never sent. Fields this build doesn't know stay as they are.
public struct DeviceSettings: Sendable {
    private let store: Store
    static let key = "settings.thisMac"

    public init(store: Store) { self.store = store }

    public var document: JSON.Object {
        store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object()
    }

    public func write(_ changes: [String: JSON?]) {
        store.set(JSON.object(applied(document, changes)).serialized, for: Self.key)
    }
}

/// What the player and the screens read: the profile's document over nothing, with this Mac's
/// fields put beside it. The two never hold the same field, so neither hides the other.
public func effectiveSettings(profile: JSON.Object?, device: JSON.Object) -> JSON.Object {
    var out = profile ?? macDefaultSettings
    for (k, v) in device where SettingScope.of(k) == .device { out[k] = v }
    return out
}

/// The profiles whose document changes with `id`'s: a profile on the shared settings shares them
/// with every other one that is (settings/profile-store.ts), one on its own has only its own.
public func settingsSharers(_ profiles: [Profile], of id: String) -> [String] {
    guard profiles.first(where: { $0.syncId == id })?.settingsLinked ?? false else { return [id] }
    return [id] + profiles.filter { $0.syncId != id && $0.settingsLinked }.map(\.syncId)
}
