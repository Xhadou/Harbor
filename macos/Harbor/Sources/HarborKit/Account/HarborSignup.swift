import Foundation

// A Harbor account made on this Mac, as the Mac makes one (account/identity.ts `registerIdentity`,
// then profile-sync/vault-keys.ts `settleWithPassword` on the first pull): the account, then a new
// vault key locked with the password, so any device signing in with that password opens it.

let nameProblem = "A username is 3 to 24 letters, numbers or underscores.", againProblem = "The two passwords don't match."

/// What is wrong with a new account's details, in the words to show; nil when nothing is. The Mac's
/// sign-up form's rule (account-auth-form.tsx): 3 to 24 ASCII letters, digits or underscores.
public func signupProblem(username: String, password: String, again: String) -> String? {
    let validName = (3...24).contains(username.utf8.count) && username.utf8.allSatisfy { b in
        (0x30...0x39).contains(b) || (0x41...0x5A).contains(b) || (0x61...0x7A).contains(b) || b == 0x5F
    }
    if !validName { return nameProblem }
    if password.length < 8 { return "Your password needs to be at least 8 characters." }
    if !password.sameUnits(again) { return againProblem }
    return nil
}

/// The account's `vaultkeys` document for a new key `raw` (vault-keys.ts `VaultKeysDoc`): its id,
/// the key under the recovery code and under the password's key. As on the Mac when the vault comes
/// on at sign-up, the recovery code isn't shown: the password opens the key.
public func vaultKeysDoc(raw: Data, wrapKey: Data, accountId: String, recoveryCode: String) -> JSON.Object {
    let kid = VaultCrypto.keyId(of: raw)
    let (salt, recovery) = VaultCrypto.wrapWithRecovery(raw, code: recoveryCode, accountId: accountId)
    let password = VaultCrypto.wrapWithPassword(raw, wrapKey: wrapKey, accountId: accountId)
    return [
        "kid": .string(kid),
        "recovery": ["v": 1, "kid": .string(kid), "salt": .string(salt), "iv": .string(recovery.iv), "ct": .string(recovery.ct)],
        "password": ["v": 1, "kid": .string(kid), "iv": .string(password.iv), "ct": .string(password.ct)],
    ]
}
