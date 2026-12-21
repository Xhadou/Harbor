import CryptoKit
import Foundation
import Testing
@testable import HarborKit

func fixture(_ name: String) throws -> JSON {
    try JSON(parsing: Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!))
}

private extension JSON {
    func s(_ k: String) -> String { self[k]!.string! }
}

/// Checked against what `src/lib/profile-sync/vault-crypto.ts` produced, as the TV app is.
struct VaultCryptoTests {
    let fx: JSON
    let raw: Data
    init() throws {
        fx = try fixture("vault-fixtures")
        raw = Data(base64Encoded: fx.s("raw"))!
    }

    @Test func keyIdMatches() { #expect(VaultCrypto.keyId(of: raw) == fx.s("kid")) }

    @Test func opensAnotherDevicesVault() throws {
        let v = fx["vault"]!, sealed = v["sealed"]!
        func open(_ context: String) -> String? {
            VaultCrypto.openVault(raw, context: context, kid: sealed.s("kid"), iv: sealed.s("iv"), ct: sealed.s("ct"))
        }
        #expect(try JSON(parsing: #require(open(v.s("context")))) == v["payload"])
        // Bound to the profile: another context does not open it.
        #expect(open("acct-123|OTHER") == nil)
    }

    @Test func opensAPackedSection() throws {
        let v = fx["packed"]!, sealed = v["sealed"]!
        let text = try #require(VaultCrypto.openVault(raw, context: v.s("context"), kid: sealed.s("kid"), iv: sealed.s("iv"), ct: sealed.s("ct")))
        let z = try #require(Data(base64Encoded: JSON(parsing: text).s("z")))
        #expect(try JSON(parsing: #require(VaultCrypto.gunzip(z))) == v["payload"])
    }

    @Test func sealsAndPacksWhatItOpens() throws {
        let big = String(repeating: "harbor é ", count: 5000)
        #expect(VaultCrypto.gunzip(VaultCrypto.gzip(big)) == big)
        #expect(VaultCrypto.gunzip(VaultCrypto.gzip("")) == "")
        #expect(VaultCrypto.gunzip(VaultCrypto.gzip(big).dropLast(3)) == nil)
        let s = VaultCrypto.sealVault(raw, context: "a|b", plain: big)
        #expect(s["v"]?.int == 2)
        #expect(VaultCrypto.openVault(raw, context: "a|b", kid: s.s("kid"), iv: s.s("iv"), ct: s.s("ct")) == big)
    }

    @Test func unwrapsWithTheRecoveryKey() throws {
        let r = fx["recovery"]!, w = r["wrap"]!
        func unwrap(_ code: String) -> Data? {
            VaultCrypto.unwrapWithRecovery(kid: w.s("kid"), salt: w.s("salt"), iv: w.s("iv"), ct: w.s("ct"), code: code, accountId: fx.s("account"))
        }
        let typed = VaultCrypto.formatCode(r.s("code")).lowercased()
        let code = try #require(VaultCrypto.normalizeCode(typed, length: VaultCrypto.recoveryCodeLength))
        #expect(unwrap(code) == raw)
        #expect(unwrap(String(code.reversed())) == nil)
    }

    @Test func locksAndUnlocksANewKey() {
        let key = VaultCrypto.newVaultKey(), kid = VaultCrypto.keyId(of: key), wrap = VaultCrypto.randomBytes(32)
        let p = VaultCrypto.wrapWithPassword(key, wrapKey: wrap, accountId: "a")
        #expect(VaultCrypto.unwrapWithPassword(kid: kid, iv: p.iv, ct: p.ct, wrapKey: wrap, accountId: "a") == key)
        #expect(VaultCrypto.unwrapWithPassword(kid: kid, iv: p.iv, ct: p.ct, wrapKey: wrap, accountId: "b") == nil)
        let code = VaultCrypto.randomCode(24)
        let (salt, r) = VaultCrypto.wrapWithRecovery(key, code: code, accountId: "a")
        #expect(VaultCrypto.unwrapWithRecovery(kid: kid, salt: salt, iv: r.iv, ct: r.ct, code: code, accountId: "a") == key)
    }

    @Test func opensALinkAnswerFromAnotherDevice() throws {
        let l = fx["link"]!, req = l["request"]!, res = l["response"]!
        let key = try P256.KeyAgreement.PrivateKey(derRepresentation: Data(base64Encoded: l.s("pkcs8"))!)
        func pending(_ code: String) -> VaultCrypto.PendingLink {
            VaultCrypto.linkRequest(code: code, id: req.s("id"), key: key, name: req.s("name"), at: req["at"]!.int!)
        }
        func open(_ p: VaultCrypto.PendingLink) -> Data? {
            VaultCrypto.openLinkResponse(p, id: res.s("id"), pub: res.s("pub"), iv: res.s("iv"), ct: res.s("ct"), at: res["at"]!.int!, mac: res.s("mac"))
        }
        let ours = pending(l.s("code"))
        #expect(ours.request.pub == req.s("pub"))
        #expect(ours.request.mac == req.s("mac"))
        #expect(open(ours) == raw)
        // A response under another code is refused.
        #expect(open(pending(VaultCrypto.randomCode(16))) == nil)
    }
}

/// The same reference values as tests/account-password-keys.test.ts: every Harbor must agree.
struct PasswordKeysTests {
    @Test func matchesTheOtherApps() {
        let keys = PasswordKeys(username: " Test.User ", password: "correct horse é")
        #expect(keys.authKey == "JCyMjx65pVmUOKHVIXkkczwVQOmYM-0l0ifN0YeBY0Y")
        #expect(keys.wrapKey.base64EncodedString() == "mK3S3FyvnMmtLrNrYht5prZMNp75JnKLSVC6KNXNRjI=")
    }

    @Test func aCombiningAccentIsTheSamePassword() {
        #expect(PasswordKeys(username: "test.user", password: "correct horse \u{e9}").authKey == PasswordKeys(username: "test.user", password: "correct horse e\u{301}").authKey)
    }
}
