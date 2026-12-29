import Foundation
import Security

/// The keychain's own calls and what it answers, one generic password per key under `service`. A test hands in one that is locked.
public protocol KeychainItems: Sendable {
    func read(_ service: String, _ key: String) -> (status: OSStatus, data: Data?)
    /// Everything under `service` in one question. iOS answers it, the Mac doesn't.
    func all(_ service: String) -> (status: OSStatus, items: [String: Data])
    func write(_ service: String, _ key: String, _ data: Data) -> OSStatus
    func delete(_ service: String, _ key: String) -> OSStatus
    func keys(_ service: String) -> (status: OSStatus, keys: [String])
}

public struct SystemKeychain: KeychainItems {
    public init() {}

    private func query(_ service: String, _ key: String? = nil) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let key { q[kSecAttrAccount as String] = key }
        return q
    }

    public func read(_ service: String, _ key: String) -> (status: OSStatus, data: Data?) {
        var q = query(service, key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        return (status, out as? Data)
    }

    public func all(_ service: String) -> (status: OSStatus, items: [String: Data]) {
        let (status, found) = list(service, data: true)
        return (status, found.reduce(into: [:]) { if let k = $1[kSecAttrAccount as String] as? String { $0[k] = $1[kSecValueData as String] as? Data } })
    }

    public func keys(_ service: String) -> (status: OSStatus, keys: [String]) {
        let (status, found) = list(service, data: false)
        return (status, found.compactMap { $0[kSecAttrAccount as String] as? String })
    }

    private func list(_ service: String, data: Bool) -> (OSStatus, [[String: Any]]) {
        var q = query(service)
        q[kSecReturnAttributes as String] = true
        if data { q[kSecReturnData as String] = true }
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        return (status, out as? [[String: Any]] ?? [])
    }

    public func write(_ service: String, _ key: String, _ data: Data) -> OSStatus {
        let found = SecItemUpdate(query(service, key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard found == errSecItemNotFound else { return found }
        var add = query(service, key)
        add[kSecValueData as String] = data
        return SecItemAdd(add as CFDictionary, nil)
    }

    public func delete(_ service: String, _ key: String) -> OSStatus { SecItemDelete(query(service, key) as CFDictionary) }
}

/// Secrets (Harbor's session, the vault key, the key the password unlocks it with, Stremio and
/// tracker sign-ins) kept in the login keychain, one generic password per key under `service`.
/// Tests use a `MemoryStore` in its place.
///
/// A phone's keychain can't be read while the phone is locked, and that is not the same as nothing being there: what
/// this process has seen of it is remembered, and what couldn't be written waits for `save`.
public final class KeychainStore: Store {
    private let service: String
    private let items: any KeychainItems
    private let memory: Locked<Memory>?

    fileprivate struct Memory: Sendable {
        var known: [String: String] = [:]
        /// All there is has been read: a key that isn't known isn't there.
        var whole = false
        /// Changed or removed while the keychain was locked.
        var unsaved: Set<String> = []
    }
    /// One for each service, whoever asks.
    private static let memories = Locked<[String: Locked<Memory>]>([:])

    #if os(iOS)
    public static let locks = true
    #else
    public static let locks = false
    #endif

    /// The new app keeps its own: `app.harbor.mac.native`, never the released app's.
    public init(service: String = "app.harbor.mac.native", items: any KeychainItems = SystemKeychain(), locks: Bool = KeychainStore.locks) {
        self.service = service; self.items = items
        memory = locks ? Self.memories.withLock { all in
            if let there = all[service] { return there }
            let new = Locked(Memory())
            all[service] = new
            return new
        } : nil
    }

    public enum Answer: Equatable, Sendable {
        case found(String), none
        /// It couldn't be read: what is there isn't known.
        case shut
    }

    private func asked(_ key: String) -> Answer {
        let (status, data) = items.read(service, key)
        if status == errSecSuccess, let data { return .found(String(decoding: data, as: UTF8.self)) }
        return status == errSecItemNotFound ? .none : .shut
    }

    public func answer(_ key: String) -> Answer {
        guard let memory else { return asked(key) }
        return memory.withLock { m in
            if m.unsaved.contains(key) { return m.known[key].map(Answer.found) ?? .none }
            let now = asked(key)
            switch now {
            case .found(let v): m.known[key] = v
            case .none: m.known[key] = nil
            case .shut: return m.known[key].map(Answer.found) ?? (m.whole ? .none : .shut)
            }
            return now
        }
    }

    public func string(_ key: String) -> String? { if case .found(let v) = answer(key) { v } else { nil } }

    /// Reads all there is. False while that can't be read; then nothing may be taken for missing.
    public func learn() -> Bool {
        guard let memory else { return true }
        save()
        return memory.withLock { m in
            let (status, all) = items.all(service)
            guard status == errSecSuccess || status == errSecItemNotFound else { return false }
            let kept = m.unsaved.reduce(into: [String: String]()) { $0[$1] = m.known[$1] }
            m.known = all.filter { !m.unsaved.contains($0.key) }.mapValues { String(decoding: $0, as: UTF8.self) }.merging(kept) { $1 }
            m.whole = true
            return true
        }
    }

    public func set(_ value: String, for key: String) {
        guard let memory else { _ = items.write(service, key, Data(value.utf8)); return }
        memory.withLock { m in
            let status = items.write(service, key, Data(value.utf8))
            m.took(key, value, status)
        }
    }

    public func remove(_ key: String) {
        guard let memory else { _ = items.delete(service, key); return }
        memory.withLock { m in
            let status = items.delete(service, key)
            m.took(key, nil, status)
        }
    }

    /// What was changed while the keychain was locked goes into it.
    public func save() {
        memory?.withLock { m in
            for key in m.unsaved {
                let value = m.known[key]
                m.took(key, value, value.map { items.write(service, key, Data($0.utf8)) } ?? items.delete(service, key))
            }
        }
    }

    /// Asked of the keychain itself, with an empty item beside the others that goes again. One that fails for any other reason than being locked counts as open, as ever.
    public var keeps: Bool {
        guard let memory else { return true }
        return memory.withLock { _ in
            guard items.write(service + ".open", "open", Data()) != errSecInteractionNotAllowed else { return false }
            _ = items.delete(service + ".open", "open")
            return true
        }
    }

    public var keys: [String] {
        guard let memory else { return items.keys(service).keys }
        return memory.withLock { m in
            let (status, there) = items.keys(service)
            guard status == errSecSuccess || status == errSecItemNotFound else { return Array(m.known.keys) }
            return Array(Set(there).subtracting(m.unsaved).union(m.unsaved.filter { m.known[$0] != nil }))
        }
    }
}

extension KeychainStore.Memory {
    /// A change, and what the keychain said to it.
    mutating func took(_ key: String, _ value: String?, _ status: OSStatus) {
        if status == errSecInteractionNotAllowed { known[key] = value; unsaved.insert(key); return }
        unsaved.remove(key)
        // Refused for another reason it isn't kept, as ever.
        if status == errSecSuccess || status == errSecItemNotFound { known[key] = value }
    }
}
