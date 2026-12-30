import HarborKit
import Observation
import SwiftUI

/// The recovery key for the sealed sign-ins: made whatever becomes of the page it was asked for on, since the old one
/// is no good by then, and shown until someone says it is saved. That one wasn't is remembered over a start.
@MainActor
@Observable
final class RecoveryKeys {
    @ObservationIgnored private let store: Store
    @ObservationIgnored private let account: () -> String?
    /// The new one, and whose it is. In memory alone.
    private var made: (code: String, account: String?)?
    /// The locks of those that went out and nobody said they saved. No key is in here.
    private var seals: [String]
    /// The lock of the one the account goes by, as far as this device knows.
    var seal: String?
    @ObservationIgnored private var making: Task<Bool, any Error>?
    private static let kept = "recoverySeals"

    init(store: Store, account: @escaping () -> String?) {
        self.store = store
        self.account = account
        seals = (store.string(Self.kept) ?? "").split(separator: " ").map(String.init)
    }

    /// Before whoever asked for it, and nobody else who signs in here.
    var fresh: String? { made.flatMap { $0.account == account() ? $0.code : nil } }
    /// The account's is one that was made here and not saved. Not so once another device has made the next.
    var unsaved: Bool { seal.map(seals.contains) ?? false }

    /// Back once it is made and shown; false where there was none to make.
    func make(_ work: @escaping (_ sends: @escaping @Sendable (String) async -> Void) async throws -> String?) async throws -> Bool {
        // Asked for again on a page opened anew: a second key would undo the first.
        if let making { return try await making.value }
        let who = account()
        let task = Task {
            defer { making = nil }
            guard let code = try await work({ [weak self] in await self?.sends($0) }) else { return false }
            withAnimation(Motion.quick) { made = (code, who) }
            return true
        }
        making = task
        return try await task.value
    }

    /// Written down before it goes out: from then on it may be the account's, whatever comes back.
    private func sends(_ seal: String) {
        seals.append(seal)
        store.set(seals.joined(separator: " "), for: Self.kept)
    }

    func saved() {
        withAnimation(Motion.quick) { made = nil }
        seals = []
        store.remove(Self.kept)
    }

    static let lost = trKey("A new recovery key was made on this device and wasn't saved. The old one no longer works.")
}

extension AppModel {
    /// Another recovery key in place of the account's. It is said when that couldn't be done.
    func newRecoveryKey() async {
        do {
            guard try await extras.recoveryKeys.make({ [vault] in try await vault.newRecoveryKey(sends: $0) }) else { return center.say(tr("Something went wrong. Try again."), bad: true) }
            await readVault()
        } catch { center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true) }
    }

    /// Turns the vault on, with its first recovery key.
    func turnVaultOn() async {
        do {
            _ = try await extras.recoveryKeys.make { [vault] in try await vault.setUp(sends: $0) }
            await refreshAccount()
        } catch { center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true) }
    }
}
