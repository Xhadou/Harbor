import Foundation

// The account's vault key from Settings › Harbor account (vault-keys.ts on the current app):
// turning the vault on, a new recovery key, and handing the key to a new device.

extension Vault {
    /// Whether this Mac kept what the password unlocks the vault with, at a sign-in.
    public var knowsPassword: Bool {
        guard let account = harbor.accountId else { return false }
        return secrets.string(passwordKeyName(account)) != nil
    }

    /// The first device on the account: a new key, and the recovery key to show once. Nil when the
    /// account has a key already, which this Mac then has to be given. `sends`: as for `newRecoveryKey`.
    public func setUp(sends: @Sendable (_ seal: String) async -> Void = { _ in }) async throws -> String? {
        guard let account = harbor.accountId else { return nil }
        let raw = VaultCrypto.newVaultKey()
        let code = VaultCrypto.randomCode(VaultCrypto.recoveryCodeLength)
        let doc: JSON.Object
        if let wrapKey = secrets.string(passwordKeyName(account)).flatMap({ Data(base64Encoded: $0) }) {
            doc = await Task.detached { vaultKeysDoc(raw: raw, wrapKey: wrapKey, accountId: account, recoveryCode: code) }.value
        } else {
            doc = Self.recoveryWrap(raw, code: code, account: account, over: JSON.Object())
        }
        if let seal = Self.sealOf(.object(doc)) { await sends(seal) }
        guard harbor.accountId == account, try await putKeys(doc, over: 0) == nil else { return nil }
        // Someone else may have signed in meanwhile: nothing of this account is kept for them.
        if harbor.accountId == account {
            wrote(Self.keys, .object(doc), over: 0)
            storeKey(raw)
        }
        return code
    }

    /// The lock of the recovery key the account goes by, as far as this Mac knows.
    public var recoverySeal: String? { Self.sealOf(docs[Self.keys]) }

    /// What the recovery key locks, as the account has it: another one with every new recovery key, and no secret.
    private static func sealOf(_ keys: JSON?) -> String? { keys?["recovery"]?["ct"]?.text }

    /// Sends the account's keys: nil once they are there, else what another device put there. Where the
    /// answer was lost they may have arrived all the same, and with them a recovery key nobody has seen.
    private func putKeys(_ doc: JSON.Object, over rev: Int) async throws -> JSON.Object? {
        do { return try await sync.push(Self.keys, baseRev: rev, value: .object(doc)) } catch {
            guard mayPassLater(error), let state = try? await sync.state(), let there = Self.sealOf(state.first { Self.keyOf($0) == Self.keys }?["value"]),
                  there == Self.sealOf(.object(doc)) else { throw error }
            return nil
        }
    }

    /// A new recovery key for the same vault key; the old one stops working. Nil when this Mac doesn't hold the key.
    /// `sends` is told the new one's lock before it goes out: from then on it may be the account's, whatever comes back.
    public func newRecoveryKey(sends: @Sendable (_ seal: String) async -> Void = { _ in }) async throws -> String? {
        guard let account = harbor.accountId, let raw = usableKey() else { return nil }
        let code = VaultCrypto.randomCode(VaultCrypto.recoveryCodeLength)
        var current = try await sync.state().first { Self.keyOf($0) == Self.keys }?.object
        for _ in 0..<4 {
            let there = current?["value"]?.object
            // Another device put a different key in meanwhile: this one is no longer the account's.
            if let there, there["kid"]?.text != VaultCrypto.keyId(of: raw) { return nil }
            let next = Self.recoveryWrap(raw, code: code, account: account, over: there ?? JSON.Object()), rev = current?["rev"]?.looseInt ?? 0
            if let seal = Self.sealOf(.object(next)) { await sends(seal) }
            guard harbor.accountId == account else { return nil }
            current = try await putKeys(next, over: rev)
            if current == nil {
                if harbor.accountId == account { wrote(Self.keys, .object(next), over: rev) }
                return code
            }
        }
        return nil
    }

    static func recoveryWrap(_ raw: Data, code: String, account: String, over doc: JSON.Object) -> JSON.Object {
        let kid = VaultCrypto.keyId(of: raw)
        let (salt, sealed) = VaultCrypto.wrapWithRecovery(raw, code: code, accountId: account)
        return doc.setting([
            ("kid", .string(kid)),
            ("recovery", ["v": 1, "kid": .string(kid), "salt": .string(salt), "iv": .string(sealed.iv), "ct": .string(sealed.ct)]),
        ])
    }

    /// The code a new device shows, typed here: the key goes to it. Its name, or nil when no device
    /// is asking with that code (yet).
    public func approveLink(_ input: String) async throws -> String? {
        guard let raw = usableKey(), let code = VaultCrypto.normalizeCode(input, length: VaultCrypto.linkCodeLength) else { return nil }
        var name: String?
        let now = now()
        try await editLink { requests, responses in
            for (_, e) in requests {
                guard let o = e.object, let at = o["at"]?.looseInt else { continue }
                func f(_ k: String) -> String { o[k]?.text ?? "" }
                let request = VaultCrypto.LinkRequest(id: f("id"), pub: f("pub"), name: f("name"), at: at, mac: f("mac"))
                guard let answer = VaultCrypto.answer(request, code: code, raw: raw, now: now) else { continue }
                responses[request.id] = .object(answer)
                name = request.name
                return
            }
        }
        return name
    }

    /// Takes the profile's Stremio login out of its vault (a sign-out here), as long as it is still the one meant.
    public func clearStremio(_ syncId: String, authKey: String) async throws -> Bool {
        try await editSealedIf(syncId, "vault") { next in
            guard next["stremio"]?["authKey"]?.text == authKey else { return false }
            next["stremio"] = nil
            return true
        }
    }
}
