import Foundation
import HarborKit

/// Whose things are here, settled before anything of the app is read (HarborKit `ParkedAccounts`), and what this
/// launch has to say about it.
@MainActor
public enum Handover {
    /// This launch follows a change of owner: the newcomer's profiles have still to come down.
    static private(set) var arrived = false
    /// The last sign-in was refused because the other account's things could not be put away.
    static private(set) var failed = false

    public static func settle() {
        let store = DefaultsStore(), secrets = KeychainStore(service: AppPaths.bundleId)
        let work = ParkedAccounts(store: store, others: ["startupArt": DefaultsStore(prefix: "startupArt.")], secrets: secrets, folder: AppPaths.support) {
            UserDefaults.standard.synchronize()
        }
        switch work.settle() {
        case .nothing: break
        case .changed(let someone): arrived = someone
        case .failed: failed = true
        }
        DeviceOwner(store: store, secrets: secrets).settle(store.string("harborUserId"))
        // What a crash kept from the React edition, and a change of owner.
        if let shared = SharedSession(bundleId: AppPaths.bundleId, environment: HarborEnvironment.current, store: store, secrets: secrets) {
            Task.detached(priority: .utility) { shared.write() }
        }
    }

    static func takeArrived() -> Bool { defer { arrived = false }; return arrived }
    static func takeFailed() -> Bool { defer { failed = false }; return failed }
}

/// A sign-in is made beside what this Mac holds: only its answer says whose account it is.
struct Arrival {
    let harbor: HarborAccount
    let vault: Vault
    let edits: AccountEdits

    init(api: String) {
        let store = MemoryStore(), secrets = MemoryStore()
        let harbor = HarborAccount(store: store, secrets: secrets, api: api)
        let vault = Vault(store: store, secrets: secrets, harbor: harbor)
        self.harbor = harbor
        self.vault = vault
        edits = AccountEdits(harbor: harbor, vault: vault, settings: VaultProfileSettings(vault: vault, primary: { nil }, local: store), store: store)
    }

    func signed(_ wrapKey: Data?) -> SignedSession? {
        var s = harbor.signed
        s?.wrapKey = wrapKey?.base64EncodedString()
        return s
    }
}

extension AppModel {
    var owner: DeviceOwner { DeviceOwner(store: store, secrets: secrets) }

    /// Someone signed in whose things are not the ones here, or the account was deleted: the next launch settles it.
    var changesHands: Bool { owner.pending != nil }

    /// Signs in here, unless another account's things are in place: then it waits for them to be put away, or
    /// the first sync would send one person's profiles to the other.
    func land(_ s: SignedSession?) async {
        guard let s else { return }
        if owner.belongsToAnother(s.id) { return owner.hold(s) }
        owner.claim(s.id)
        await harbor.adopt(s)
        await refreshAccount()
    }
}
