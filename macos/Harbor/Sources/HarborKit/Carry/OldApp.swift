import Foundation
import Security

/// What the app before this one, a web view in a Tauri shell, holds on this Mac: its local
/// storage, its one Keychain item, and the copy of its settings it kept as a file.
public struct OldApp: Sendable {
    /// `harbor.*` of its local storage, without the caches.
    public var local: [String: String]
    /// Its sign-ins by name: the session, the vault's key, trackers.
    public var secrets: JSON.Object
    /// The settings that were on when they were last saved.
    public var settingsFile: JSON.Object?

    public init(local: [String: String], secrets: JSON.Object = JSON.Object(), settingsFile: JSON.Object? = nil) {
        self.local = local; self.secrets = secrets; self.settingsFile = settingsFile
    }

    public enum Failure: Error { case nothing, storage(any Error) }

    /// Reads `bundleId`'s data and changes none of it. Throws `nothing` where that app never ran.
    /// The Keychain item opens without a question for an app with the same bundle id, signed by the
    /// same team; for any other macOS asks the person first. Refused, it reads as empty: everything
    /// else is still taken, and signing in brings the rest.
    public static func read(bundleId: String, library: URL = .libraryDirectory) throws -> OldApp {
        let file = library.appending(path: "Application Support/\(bundleId)/settings.json")
        let settings = (try? Data(contentsOf: file)).flatMap { try? JSON(parsing: $0) }?.object
        guard let storage = LocalStorageFile.find(library: library, bundleId: bundleId) else {
            guard let settings else { throw Failure.nothing }
            return OldApp(local: [:], secrets: secrets(bundleId), settingsFile: settings)
        }
        let local: [String: String]
        do { local = try LocalStorageFile.read(storage, wanted: CarryOver.wants) } catch { throw Failure.storage(error) }
        return OldApp(local: local, secrets: secrets(bundleId), settingsFile: settings)
    }

    /// Whether a sign-in of `account` can be put there: its things are that account's, or nobody's yet (device-owner.ts
    /// `belongsToAnother`). What can't be read says no.
    static func takes(_ account: String, bundleId: String, library: URL = .libraryDirectory) -> Bool {
        guard let storage = LocalStorageFile.find(library: library, bundleId: bundleId) else { return true }
        let names: Set<String> = ["harbor.account.owner", "harbor.sync.account", "harbor.account.change", "harbor.account.away"]
        guard let kept = try? LocalStorageFile.read(storage, wanted: names.contains), kept["harbor.account.change"] == nil else { return false }
        if let owner = kept["harbor.account.owner"]?.nilIfBlank ?? kept["harbor.sync.account"]?.nilIfBlank { return owner == account }
        let away = kept["harbor.account.away"].flatMap { try? JSON(parsing: $0) }?.array ?? []
        return !away.contains(.string(account))
    }

    /// One JSON object under the account "secrets" (secret_vault.rs); empty when it signed in to nothing.
    static func secrets(_ service: String) -> JSON.Object {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "secrets",
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return JSON.Object() }
        guard status == errSecSuccess, let data = found as? Data else {
            Log.carry.error("the old app's Keychain item could not be read (\(status))")
            return JSON.Object()
        }
        return (try? JSON(parsing: data))?.object ?? JSON.Object()
    }
}
