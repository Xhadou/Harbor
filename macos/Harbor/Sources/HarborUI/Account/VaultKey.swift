import Foundation
import HarborKit

extension AppModel {
    /// This device just got the vault's key: what it seals can be read now.
    func unlocked() async {
        await refreshAccount()
        refreshHome()
    }

    enum Linked { case done, expired, unreachable, left }

    /// Asks the account's other devices for the key, `shown` getting the code to type there, and
    /// waits for one to hand it over. `name` is what they call this one.
    func link(name: String = "Mac", shown: (String) -> Void) async -> Linked {
        do { shown(try await vault.requestLink(name: name)) } catch { return .unreachable }
        let until = Date().addingTimeInterval(Double(Vault.codeLifetimeMs) / 1000)
        while Date() < until, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, (try? await vault.checkLink()) == true {
                await unlocked()
                return .done
            }
        }
        // On a task of its own: this one may have been called off.
        await Task { [vault] in _ = try? await vault.cancelLink() }.value
        return Task.isCancelled ? .left : .expired
    }

    func unlockWithPassword(_ password: String) async -> String? {
        guard let name = harbor.username else { return tr("Something went wrong. Try again.") }
        do {
            await vault.rememberPasswordKey(try await harbor.signIn(username: name, password: password))
            await unlocked()
            return vaultStatus == .ready ? nil : tr("This device needs your key")
        } catch {
            return (error as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.")
        }
    }
}
