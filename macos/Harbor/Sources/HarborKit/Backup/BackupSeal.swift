import CommonCrypto
import CryptoKit
import Foundation

/// The sign-ins and keys of a back-up file, sealed with a passphrase (backup-seal.ts): AES-256-GCM, the
/// key made from the passphrase by PBKDF2-SHA256 over a random salt. A wrong passphrase or a changed
/// file fails instead of restoring garbage; the rest of the file stays readable without it.
public struct SealedEntries: Hashable, Sendable {
    public var rounds: Int
    public var salt: Data
    public var iv: Data
    public var data: Data

    public struct WrongPassphrase: Error {}

    public static let shortest = 8
    public static let usualRounds = 600_000
    /// Bound to the format, so sealed data can't be moved into another kind of file.
    private static let context = Data("harbor-backup-sealed-v1".utf8)

    /// Slow on purpose, as opening is: call both off the main thread.
    public init(_ entries: [String: String], passphrase: String, rounds: Int = usualRounds) {
        self.rounds = rounds
        salt = VaultCrypto.randomBytes(16)
        iv = VaultCrypto.randomBytes(12)
        let plain = JSON.object(JSON.Object(entries.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })).data
        let box = try! AES.GCM.seal(plain, using: Self.key(passphrase, salt, rounds), nonce: AES.GCM.Nonce(data: iv), authenticating: Self.context)
        data = box.ciphertext + box.tag
    }

    public init?(_ json: JSON?) {
        // A file can't make the restore spin for minutes, or make a key with almost no work.
        guard let o = json?.object, o["v"]?.int == 1, o["kdf"]?.string == "PBKDF2-SHA256", let rounds = o["iterations"]?.int, (100_000...10_000_000).contains(rounds),
              let salt = o["salt"]?.string, let iv = o["iv"]?.string, let data = o["data"]?.string else { return nil }
        self.rounds = rounds
        self.salt = Data(base64Encoded: salt) ?? Data(); self.iv = Data(base64Encoded: iv) ?? Data(); self.data = Data(base64Encoded: data) ?? Data()
    }

    public var json: JSON {
        ["v": 1, "kdf": "PBKDF2-SHA256", "iterations": JSON(rounds), "salt": .string(salt.base64EncodedString()), "iv": .string(iv.base64EncodedString()),
         "data": .string(data.base64EncodedString())]
    }

    public func open(_ passphrase: String) throws -> [String: String] {
        guard data.count > 16, !salt.isEmpty, let nonce = try? AES.GCM.Nonce(data: iv),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: data.dropLast(16), tag: data.suffix(16)),
              let plain = try? AES.GCM.open(box, using: Self.key(passphrase, salt, rounds), authenticating: Self.context) else { throw WrongPassphrase() }
        var out: [String: String] = [:]
        for (k, v) in (try JSON(parsing: plain)).object ?? JSON.Object() { if let v = v.string { out[k] = v } }
        return out
    }

    private static func key(_ passphrase: String, _ salt: Data, _ rounds: Int) -> SymmetricKey {
        // The same passphrase typed on another keyboard or system can arrive in another normal form.
        let secret = Array(passphrase.precomposedStringWithCanonicalMapping.utf8), salt = Array(salt)
        var out = [UInt8](repeating: 0, count: 32)
        let done = secret.withUnsafeBytes { p in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress?.assumingMemoryBound(to: CChar.self), secret.count, salt, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        }
        precondition(done == kCCSuccess, "PBKDF2 failed: \(done)")
        return SymmetricKey(data: out)
    }
}
