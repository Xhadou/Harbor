import Foundation

/// A phone's keychain outlives the app: deleted and installed again, Harbor finds the last one's sign-in there, and none
/// of its settings, which went with it. Such a sign-in is nobody's: without the account's id the vault stays shut, and
/// with it the PINs. Asked at every start of the phone's app before anything is made of what is kept; the Mac doesn't ask.
public struct NewInstall {
    static let key = "installed"
    /// Any of these says that Harbor was here before, also one from before `key` was written.
    static let signs: Set<String> = [key, "harborKnown", "harborUser", "harborUserId", "roster", DeviceOwner.owner, DeviceOwner.change, DeviceOwner.away]

    let store: Store
    let secrets: Store
    /// The settings' names as they stand on disk; nil where they can't be read.
    let onDisk: () -> Set<String>?
    /// What else is in the keychain.
    let clears: () -> Void

    public init(store: Store, secrets: Store, onDisk: @escaping () -> Set<String>?, clears: @escaping () -> Void = {}) {
        self.store = store; self.secrets = secrets; self.onDisk = onDisk; self.clears = clears
    }

    /// False: the settings can't be read now, and what isn't in them isn't known. Nothing is touched then. The keychain
    /// has to have been read before.
    public func settle() -> Bool {
        if !Self.signs.contains(where: { store.string($0) != nil }) {
            guard let there = onDisk(), there.isDisjoint(with: Self.signs) else { return false }
            let left = secrets.keys
            if !left.isEmpty { Log.account.notice("a new install: what the last one left in the keychain goes") }
            left.forEach(secrets.remove)
            clears()
            // Quit in the middle, the next start does the rest.
            guard secrets.keys.isEmpty else { return true }
        }
        if store.string(Self.key) == nil { store.set("true", for: Self.key) }
        // A sign-out whose end the keychain didn't take.
        if store.string("harborUserId") == nil, secrets.string("harborToken") != nil, DeviceOwner(store: store, secrets: secrets).pending == nil { HarborAccount.forgetSession(store, secrets) }
        return true
    }

    /// The names in a settings file, as `DefaultsStore` has them; none where there is no such file.
    public static func names(in file: URL, prefix: String = "harbor.") -> Set<String>? {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return [] }
        guard let data = try? Data(contentsOf: file), let all = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return Set(all.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
    }
}
