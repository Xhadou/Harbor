import HarborKit
import LocalAuthentication
import SwiftUI

/// Where the right of a face to stand in for a PIN is kept: per PIN, the moment that PIN was set. Never the PIN or its hash.
protocol FaceKeys: Sendable {
    /// What is kept, readable without a face.
    var kept: [String: Int] { get }
    func keep(_ id: String, _ stamp: Int) -> Bool
    /// The stamp, given only to a face this phone knew when it was kept.
    func open(_ id: String, with face: LAContext) -> Int?
    func drop(_ id: String)
}

/// In the keychain, on this phone alone; gone by itself when another face is enrolled or the phone's code is taken off.
struct FaceKeychain: FaceKeys {
    private static let service = "app.harbor.phone.face"

    private func query(_ id: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service]
        if let id { q[kSecAttrAccount as String] = id }
        return q
    }

    private static var quietly: LAContext { let c = LAContext(); c.interactionNotAllowed = true; return c }

    var kept: [String: Int] {
        var q = query(), out: CFTypeRef?
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        q[kSecUseAuthenticationContext as String] = Self.quietly
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let all = out as? [[String: Any]] else { return [:] }
        return Dictionary(all.compactMap { a in
            guard let id = a[kSecAttrAccount as String] as? String, let t = (a[kSecAttrLabel as String] as? String).flatMap(Int.init) else { return nil }
            return (id, t)
        }, uniquingKeysWith: { a, _ in a })
    }

    func keep(_ id: String, _ stamp: Int) -> Bool {
        drop(id)
        guard let door = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else { return false }
        var q = query(id)
        q[kSecAttrAccessControl as String] = door
        q[kSecAttrLabel as String] = String(stamp)
        q[kSecValueData as String] = Data(String(stamp).utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    func open(_ id: String, with face: LAContext) -> Int? {
        var q = query(id), out: CFTypeRef?
        q[kSecReturnData as String] = true
        q[kSecUseAuthenticationContext as String] = face
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return Int(String(decoding: data, as: UTF8.self))
    }

    func drop(_ id: String) { SecItemDelete(query(id) as CFDictionary) }
}

/// Face ID in place of a PIN, on this phone, once the PIN itself was typed here. A PIN that changes, a profile that goes
/// and an account that signs out take it with them.
@MainActor
@Observable
final class FaceDoor {
    static let shared = FaceDoor()
    private(set) var kept: [String: Int]
    @ObservationIgnored private let keys: any FaceKeys
    @ObservationIgnored private let look: @MainActor () async -> LAContext?

    init(keys: any FaceKeys = FaceKeychain(), look: @escaping @MainActor () async -> LAContext? = FaceDoor.look) {
        self.keys = keys; self.look = look
        kept = keys.kept
    }

    /// The PIN that is asked for `p`: a child's is its parent's.
    private func id(_ app: AppModel, _ p: Profile) -> String {
        let parent = PinStore.parent(p.syncId)
        return app.hasParentPin(p) && app.pins.has(parent) ? parent : p.syncId
    }

    private func stamp(_ app: AppModel, _ id: String) -> Int? { app.pins.entry(id).flatMap { $0.hash == nil ? nil : $0.t } }

    func isOn(_ app: AppModel, _ p: Profile) -> Bool {
        _ = app.center.pinsChanged
        let id = id(app, p)
        return kept[id] != nil && kept[id] == stamp(app, id)
    }

    /// Only from where `p`'s PIN was just typed.
    @discardableResult
    func allow(_ app: AppModel, _ p: Profile) -> Bool {
        let id = id(app, p)
        guard let t = stamp(app, id), keys.keep(id, t) else { return false }
        kept[id] = t
        return true
    }

    func forbid(_ app: AppModel, _ p: Profile) { drop(id(app, p)) }

    private func drop(_ id: String) { keys.drop(id); kept[id] = nil }

    /// Whether a face opened it. Not while wrong tries make the PIN wait.
    func opens(_ app: AppModel, _ p: Profile) async -> Bool {
        guard isOn(app, p), app.pinWaitMs(p) == 0, let face = await look() else { return false }
        let id = id(app, p), keys = keys
        guard let t = await Task.detached(operation: { keys.open(id, with: face) }).value, t == stamp(app, id) else {
            // Another face was enrolled since, or the PIN changed meanwhile.
            drop(id)
            return false
        }
        app.pinGuard.forget(p.syncId, parent: app.hasParentPin(p))
        return true
    }

    /// Puts away what no longer stands for a PIN there is.
    func settle(_ app: AppModel, signedIn: Bool) {
        guard signedIn else { return kept.keys.forEach(drop) }
        // None yet: they have still to come.
        guard !app.profiles.isEmpty else { return }
        let there = Set(app.profiles.flatMap { [$0.syncId, PinStore.parent($0.syncId)] })
        for (id, t) in kept where !there.contains(id) || stamp(app, id) != t { drop(id) }
    }

    // MARK: The phone's own

    /// Nil where the phone has none set up.
    static var kind: (name: String, symbol: String)? {
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return c.biometryType == .touchID ? ("Touch ID", "touchid") : ("Face ID", "faceid")
    }

    private static func look() async -> LAContext? {
        let c = LAContext()
        // The way round it is the PIN, on the page under it.
        c.localizedFallbackTitle = ""
        return (try? await c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: tr("Open the profile without typing its PIN."))) == true ? c : nil
    }
}
