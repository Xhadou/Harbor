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
    /// account has a key already, which this Mac then has to be given.
    public func setUp() async throws -> String? {
        guard let account = harbor.accountId else { return nil }
        let raw = VaultCrypto.newVaultKey()
        let code = VaultCrypto.randomCode(VaultCrypto.recoveryCodeLength)
        let doc: JSON.Object
        if let wrapKey = secrets.string(passwordKeyName(account)).flatMap({ Data(base64Encoded: $0) }) {
            doc = await Task.detached { vaultKeysDoc(raw: raw, wrapKey: wrapKey, accountId: account, recoveryCode: code) }.value
        } else {
            doc = Self.recoveryWrap(raw, code: code, account: account, over: JSON.Object())
        }
        guard try await sync.push(Self.keys, baseRev: 0, value: .object(doc)) == nil else { return nil }
        docs[Self.keys] = .object(doc)
        saveDocs()
        storeKey(raw)
        return code
    }

    /// A new recovery key for the same vault key; the old one stops working. Nil when this Mac doesn't hold the key.
    public func newRecoveryKey() async throws -> String? {
        guard let account = harbor.accountId, let raw = usableKey() else { return nil }
        let code = VaultCrypto.randomCode(VaultCrypto.recoveryCodeLength)
        var current = try await sync.state().first { Self.keyOf($0) == Self.keys }?.object
        for _ in 0..<4 {
            let next = Self.recoveryWrap(raw, code: code, account: account, over: current?["value"]?.object ?? JSON.Object())
            current = try await sync.push(Self.keys, baseRev: current?["rev"]?.looseInt ?? 0, value: .object(next))
            if current == nil {
                docs[Self.keys] = .object(next)
                saveDocs()
                return code
            }
            // Another device put a different key in meanwhile: this one is no longer the account's.
            if current?["value"]?["kid"]?.text != VaultCrypto.keyId(of: raw) { return nil }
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
