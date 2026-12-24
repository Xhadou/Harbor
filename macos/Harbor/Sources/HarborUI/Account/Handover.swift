import AppKit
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

    /// Opens Harbor afresh, the page gone dark first.
    func openAfresh() {
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            do {
                try UpdateInstaller(app: Bundle.main.bundleURL, current: Self.version, bundleId: AppPaths.bundleId)
                    .relaunch(clearing: nil, environment: HarborEnvironment.current.filter { $0.key.hasPrefix("HARBOR_") })
                // From the run loop: quitting waits for work on the main actor, which this task would be holding.
                // In every mode: the system's offer of a password follows the pointer in one of its own.
                NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
            } catch {
                log.error("not opened again: \(error.localizedDescription, privacy: .public)")
                gate?.stay()
            }
        }
    }
}
