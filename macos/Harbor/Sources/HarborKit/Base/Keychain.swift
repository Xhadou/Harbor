import Foundation
import Security

/// Secrets (Harbor's session, the vault key, the key the password unlocks it with, Stremio and
/// tracker sign-ins) kept in the login keychain, one generic password per key under `service`.
/// Tests use a `MemoryStore` in its place.
public final class KeychainStore: Store {
    private let service: String

    /// The new app keeps its own: `app.harbor.mac.native`, never the released app's.
    public init(service: String = "app.harbor.mac.native") { self.service = service }

    private func query(_ key: String? = nil) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let key { q[kSecAttrAccount as String] = key }
        return q
    }

    public func string(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let found = SecItemUpdate(query(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if found == errSecItemNotFound {
            var add = query(key)
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    public func remove(_ key: String) { SecItemDelete(query(key) as CFDictionary) }

    public var keys: [String] {
        var q = query()
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let items = out as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}
