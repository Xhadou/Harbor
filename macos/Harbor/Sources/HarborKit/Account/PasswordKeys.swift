import CommonCrypto
import Foundation

/// `src/lib/account/password-keys.ts`: the password stays on this Mac. `authKey` is what the
/// server checks at sign-in; `wrapKey` locks the vault key and is never sent.
public struct PasswordKeys: Sendable {
    public let authKey: String
    public let wrapKey: Data

    private static let rounds: UInt32 = 600_000
    private static let label = "harbor-account-v1"

    /// Slow on purpose: call off the main thread.
    public init(username: String, password: String) {
        let secret = Array(password.precomposedStringWithCanonicalMapping.utf8)
        let salt = Array("\(Self.label)|\(username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())".utf8)
        var master = [UInt8](repeating: 0, count: 32)
        let done = secret.withUnsafeBytes { p in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress?.assumingMemoryBound(to: CChar.self), secret.count, salt, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), Self.rounds, &master, master.count)
        }
        precondition(done == kCCSuccess, "PBKDF2 failed: \(done)")
        func expand(_ info: String) -> Data { VaultCrypto.hkdf(Data(master), salt: Data(Self.label.utf8), info: info) }
        authKey = expand("harbor-auth-v1").base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        wrapKey = expand("harbor-vault-password-v1")
    }
}
