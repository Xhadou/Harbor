import HarborKit
import LocalAuthentication
import SwiftUI

/// Where the right of a face, or a finger, to stand in for a PIN is kept: per profile, the moment its PIN was set. Never the PIN or its hash.
protocol FaceKeys: Sendable {
    /// What is kept, readable without a face.
    var kept: [String: Int] { get }
    func keep(_ id: String, _ stamp: Int) -> Bool
    /// The stamp, given only to a face this phone knew when it was kept.
    func open(_ id: String, with face: LAContext) -> Int?
    func drop(_ id: String)
    /// Everything, also what no list knows of any more.
    func clear()
}

#if os(iOS)
/// In the keychain, on this phone alone; gone by itself when another face is enrolled or the phone's code is taken off.
/// Which profiles have one stands beside it, in `names`: the keychain may not say without a face, and what isn't known
/// couldn't be taken away.
struct FaceKeychain: FaceKeys {
    private static let service = "app.harbor.phone.face", list = "facePins"
    nonisolated(unsafe) var names = UserDefaults.standard

    private func query(_ id: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service]
        if let id { q[kSecAttrAccount as String] = id }
        return q
    }

    var kept: [String: Int] { names.dictionary(forKey: Self.list) as? [String: Int] ?? [:] }
    private func note(_ id: String, _ stamp: Int?) {
        var all = kept
        all[id] = stamp
        names.set(all, forKey: Self.list)
    }

    func keep(_ id: String, _ stamp: Int) -> Bool {
        drop(id)
        guard let door = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else { return false }
        var q = query(id)
        q[kSecAttrAccessControl as String] = door
        q[kSecValueData as String] = Data(String(stamp).utf8)
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { return false }
        note(id, stamp)
        return true
    }

    func open(_ id: String, with face: LAContext) -> Int? {
        var q = query(id), out: CFTypeRef?
        q[kSecReturnData as String] = true
        q[kSecUseAuthenticationContext as String] = face
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return Int(String(decoding: data, as: UTF8.self))
    }

    func drop(_ id: String) { SecItemDelete(query(id) as CFDictionary); note(id, nil) }

    func clear() {
        kept.keys.forEach(drop)
        SecItemDelete(query() as CFDictionary)
    }
}
#else
/// On this Mac alone, beside a mark of the fingers it knew then: with another one enrolled, or one gone, the mark differs
/// and nothing opens. (The keychain gives such a lock only to apps with a provisioning profile, which this one hasn't.)
struct FingerNotes: FaceKeys {
    private static let list = "fingerPins", marks = "fingerMarks"
    nonisolated(unsafe) var notes = UserDefaults.standard
    /// The mark of the fingers the Mac knows.
    var mark: @Sendable (LAContext?) -> Data? = { c in
        // Known with the lid shut too.
        let c = c ?? LAContext()
        c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return c.domainState.biometry.stateHash
    }

    var kept: [String: Int] { notes.dictionary(forKey: Self.list) as? [String: Int] ?? [:] }
    private var known: [String: Data] { notes.dictionary(forKey: Self.marks) as? [String: Data] ?? [:] }

    private func note(_ id: String, _ stamp: Int?, _ mark: Data?) {
        var stamps = kept, marks = known
        stamps[id] = stamp; marks[id] = mark
        notes.set(stamps, forKey: Self.list); notes.set(marks, forKey: Self.marks)
    }

    func keep(_ id: String, _ stamp: Int) -> Bool {
        guard let now = mark(nil) else { return false }
        note(id, stamp, now)
        return true
    }

    func open(_ id: String, with face: LAContext) -> Int? {
        guard let then = known[id], then == mark(face) else { return nil }
        return kept[id]
    }

    func drop(_ id: String) { note(id, nil, nil) }
    func clear() { notes.removeObject(forKey: Self.list); notes.removeObject(forKey: Self.marks) }
}
#endif

/// Face ID or Touch ID in place of a profile's PIN on the way into it, on this device, once the PIN itself was typed here. It opens
/// nothing else: Settings, a child's profile and whatever else asks for a PIN want it typed. A PIN that changes, a
/// profile that goes and an account that signs out take it with them.
@MainActor
@Observable
final class FaceDoor {
    static let shared = FaceDoor()
    private(set) var kept: [String: Int]
    @ObservationIgnored private let keys: any FaceKeys
    @ObservationIgnored private let look: @MainActor (LAContext) async -> Bool

    init(keys: any FaceKeys = FaceDoor.own, look: @escaping @MainActor (LAContext) async -> Bool = FaceDoor.look) {
        self.keys = keys; self.look = look
        kept = keys.kept
    }

    /// When the PIN was set that opens `p`. None where a face may not stand in for it: a child's is its parent's.
    func stamp(_ app: AppModel, _ p: Profile) -> Int? { p.kid ? nil : app.pins.entry(p.syncId).flatMap { $0.hash == nil ? nil : $0.t } }

    func isOn(_ app: AppModel, _ p: Profile) -> Bool {
        _ = app.center.pinsChanged
        return kept[p.syncId] != nil && kept[p.syncId] == stamp(app, p)
    }

    /// `typed`: the stamp of the PIN that was typed here, taken as it was. Another device may have set a new one since.
    @discardableResult
    func allow(_ app: AppModel, _ p: Profile, typed: Int?) -> Bool {
        guard let typed, typed == stamp(app, p), keys.keep(p.syncId, typed) else { return false }
        kept[p.syncId] = typed
        return true
    }

    func forbid(_ p: Profile) { drop(p.syncId) }

    private func drop(_ id: String) { keys.drop(id); kept[id] = nil }

    /// Whether a face opened it. Not while wrong tries make the PIN wait. `face`: the one a view of the page's own shows.
    func opens(_ app: AppModel, _ p: Profile, with face: LAContext = LAContext()) async -> Bool {
        guard isOn(app, p), app.pinWaitMs(p) == 0, await look(face) else { return false }
        let id = p.syncId, keys = keys
        // It has answered: only read from here on.
        nonisolated(unsafe) let face = face
        guard let t = await Task.detached(operation: { keys.open(id, with: face) }).value, t == stamp(app, p) else {
            // Another face was enrolled since, or the PIN changed meanwhile.
            drop(id)
            return false
        }
        app.pinGuard.forget(p.syncId)
        return true
    }

    /// Puts away what no longer stands for a PIN there is.
    func settle(_ app: AppModel, signedIn: Bool) {
        guard signedIn else {
            keys.clear(); kept = [:]
            return app.store.remove(Self.asked)
        }
        // None yet: they have still to come.
        guard !app.profiles.isEmpty else { return }
        let stamps = Dictionary(app.profiles.map { ($0.syncId, stamp(app, $0)) }, uniquingKeysWith: { a, _ in a })
        for (id, t) in kept where stamps[id] != t { drop(id) }
        let known = askedOf(app), there = known.intersection(stamps.keys)
        if there != known { app.store.set(there.sorted().joined(separator: "|"), for: Self.asked) }
    }

    // MARK: The offer

    private static let asked = "faceAsked"
    private func askedOf(_ app: AppModel) -> Set<String> { Set((app.store.string(Self.asked) ?? "").split(separator: "|").map(String.init)) }

    /// Whether `p` was never asked about its face. It is from now on.
    func asksFirst(_ app: AppModel, _ p: Profile) -> Bool {
        let known = askedOf(app)
        guard !known.contains(p.syncId) else { return false }
        app.store.set((known.union([p.syncId])).sorted().joined(separator: "|"), for: Self.asked)
        return true
    }

    // MARK: The device's own

    /// Whether it can be asked for now: not on a Mac with its lid shut, nor after too many wrong ones.
    static var ready: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) }

    /// Nil where the device has none set up.
    static var kind: (name: String, symbol: String)? {
        let c = LAContext(), now = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        #if os(iOS)
        guard now else { return nil }
        #else
        guard now || c.domainState.biometry.stateHash != nil else { return nil }
        #endif
        return c.biometryType == .touchID ? ("Touch ID", "touchid") : ("Face ID", "faceid")
    }

    #if os(iOS)
    static let own: any FaceKeys = FaceKeychain()
    #else
    static let own: any FaceKeys = FingerNotes()
    #endif

    private static func look(_ c: LAContext) async -> Bool {
        // The way round it is the PIN, on the page under it.
        c.localizedFallbackTitle = ""
        return (try? await c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: tr("Open the profile without typing its PIN."))) == true
    }
}

/// Keeps what stands in for a PIN in step with the PINs, the profiles and the account there are.
struct DoorsSettle: ViewModifier {
    let app: AppModel
    private struct Doors: Equatable { let pins: Int, there: [String], out: Bool }

    func body(content: Content) -> some View {
        content.onChange(of: Doors(pins: app.center.pinsChanged, there: app.profiles.map(\.syncId), out: app.phase == .signIn), initial: true) { FaceDoor.shared.settle(app, signedIn: app.harbor.signedIn) }
    }
}
