import CryptoKit
import Foundation

/// The account vault of `src/lib/profile-sync/vault-crypto.ts`, byte for byte: AES-256-GCM,
/// HKDF-SHA256, HMAC-SHA256 and ECDH P-256 with the same labels, so what any Harbor sealed opens
/// here and the other way round. The tests check it against fixtures the TypeScript made.
public enum VaultCrypto {
    // MARK: Codes

    /// No I, O, 0 or 1: nothing a person can misread.
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    public static let linkCodeLength = 16
    public static let recoveryCodeLength = 24

    public static func randomBytes(_ n: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<n).map { _ in UInt8.random(in: .min ... .max, using: &g) })
    }

    public static func randomCode(_ length: Int) -> String {
        String(randomBytes(length).map { alphabet[Int($0 & 31)] })
    }

    /// What the user typed, without spaces or dashes; nil if it is not a code.
    public static func normalizeCode(_ input: String, length: Int) -> String? {
        let s = input.uppercased().filter { $0 != "-" && !$0.isWhitespace }
        return s.count == length && s.allSatisfy(alphabet.contains) ? s : nil
    }

    public static func formatCode(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }

    // MARK: Primitives

    static func hmac(_ key: Data, _ data: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
    }

    /// One 32-byte block, as WebCrypto's deriveBits(…, 256).
    static func hkdf(_ secret: Data, salt: Data, info: String) -> Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: salt, info: Data(info.utf8), outputByteCount: 32)
            .withUnsafeBytes { Data($0) }
    }

    public struct Sealed: Hashable, Sendable {
        public let iv: String
        public let ct: String
    }

    /// WebCrypto puts the tag after the ciphertext.
    static func aesSeal(_ key: Data, _ plain: Data, aad: String, iv: AES.GCM.Nonce = .init()) -> Sealed {
        let box = try! AES.GCM.seal(plain, using: SymmetricKey(data: key), nonce: iv, authenticating: Data(aad.utf8))
        return Sealed(iv: Data(box.nonce).base64EncodedString(), ct: (box.ciphertext + box.tag).base64EncodedString())
    }

    /// Nil unless this key sealed it with this `aad`, unaltered.
    static func aesOpen(_ key: Data, iv: String, ct: String, aad: String) -> Data? {
        guard let iv = Data(base64Encoded: iv), let nonce = try? AES.GCM.Nonce(data: iv),
              let all = Data(base64Encoded: ct), all.count >= 16,
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: all.dropLast(16), tag: all.suffix(16))
        else { return nil }
        return try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: Data(aad.utf8))
    }

    /// A short public name for a vault key, to tell whether two devices hold the same one.
    public static func keyId(of raw: Data) -> String {
        Data(SHA256.hash(data: Data("harbor-vault-kid|".utf8) + raw).prefix(12)).base64EncodedString()
    }

    // MARK: Documents

    /// The JSON text a sealed document holds, or nil unless this key sealed it for `context`.
    public static func openVault(_ raw: Data, context: String, kid: String, iv: String, ct: String) -> String? {
        guard kid == keyId(of: raw) else { return nil }
        return aesOpen(raw, iv: iv, ct: ct, aad: "harbor-vault-v2|\(context)").map { String(decoding: $0, as: UTF8.self) }
    }

    /// `{ v: 2, kid, iv, ct }` over the JSON text, bound to `context`.
    public static func sealVault(_ raw: Data, context: String, plain: String) -> JSON {
        let s = aesSeal(raw, Data(plain.utf8), aad: "harbor-vault-v2|\(context)")
        return ["v": 2, "kid": .string(keyId(of: raw)), "iv": .string(s.iv), "ct": .string(s.ct)]
    }

    // MARK: The vault key, locked

    public static func newVaultKey() -> Data { randomBytes(32) }

    private static func checked(_ raw: Data?, _ kid: String) -> Data? {
        raw.flatMap { $0.count == 32 && keyId(of: $0) == kid ? $0 : nil }
    }

    /// The vault key, or nil if the code is wrong or the wrap was altered.
    public static func unwrapWithRecovery(kid: String, salt: String, iv: String, ct: String, code: String, accountId: String) -> Data? {
        let label = "harbor-vault-recovery|\(accountId)"
        guard let salt = Data(base64Encoded: salt) else { return nil }
        // 120 random bits need no slow derivation: there is nothing to guess faster than the key itself.
        return checked(aesOpen(hkdf(Data(code.utf8), salt: salt, info: label), iv: iv, ct: ct, aad: label), kid)
    }

    public static func wrapWithRecovery(_ raw: Data, code: String, accountId: String) -> (salt: String, sealed: Sealed) {
        let label = "harbor-vault-recovery|\(accountId)"
        let salt = randomBytes(16)
        return (salt.base64EncodedString(), aesSeal(hkdf(Data(code.utf8), salt: salt, info: label), raw, aad: label))
    }

    /// The vault key, or nil if the password's key is not the one it was locked with.
    public static func unwrapWithPassword(kid: String, iv: String, ct: String, wrapKey: Data, accountId: String) -> Data? {
        checked(aesOpen(wrapKey, iv: iv, ct: ct, aad: "harbor-vault-password|\(accountId)"), kid)
    }

    public static func wrapWithPassword(_ raw: Data, wrapKey: Data, accountId: String) -> Sealed {
        aesSeal(wrapKey, raw, aad: "harbor-vault-password|\(accountId)")
    }

    // MARK: Linking a device

    public struct LinkRequest: Hashable, Sendable {
        public let id, pub, name: String
        public let at: Int
        public let mac: String
    }

    public struct PendingLink: Sendable {
        public let code: String
        public let request: LinkRequest
        let privateKey: P256.KeyAgreement.PrivateKey
    }

    private static func linkMac(_ code: String, _ id: String, _ parts: [String]) -> Data {
        hmac(hkdf(Data(code.utf8), salt: Data(id.utf8), info: "harbor-vault-link-mac"), Data(parts.joined(separator: "|").utf8))
    }

    private static func transportKey(_ key: P256.KeyAgreement.PrivateKey, peer: String, code: String, id: String) throws -> Data {
        guard let pub = Data(base64Encoded: peer) else { throw CryptoKitError.incorrectParameterSize }
        let shared = try key.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: pub))
        // The code goes into the key too: even a broken MAC check could not hand over the key.
        return hkdf(shared.withUnsafeBytes { Data($0) }, salt: Data((id + code).utf8), info: "harbor-vault-link-key")
    }

    /// This device asks: a request to publish, the code to show, and the key to keep in memory.
    public static func createLinkRequest(name: String, now: Date = .now) -> PendingLink {
        linkRequest(code: randomCode(linkCodeLength), id: randomCode(16), key: .init(), name: name, at: Int(now.timeIntervalSince1970 * 1000))
    }

    static func linkRequest(code: String, id: String, key: P256.KeyAgreement.PrivateKey, name: String, at: Int) -> PendingLink {
        let pub = key.publicKey.x963Representation.base64EncodedString()
        let tag = linkMac(code, id, ["req", id, pub, name, String(at)]).base64EncodedString()
        return PendingLink(code: code, request: LinkRequest(id: id, pub: pub, name: name, at: at, mac: tag), privateKey: key)
    }

    /// The vault key, or nil if this response is not from a device the user typed the code on.
    public static func openLinkResponse(_ pending: PendingLink, id: String, pub: String, iv: String, ct: String, at: Int, mac: String) -> Data? {
        let req = pending.request
        guard id == req.id, let tag = Data(base64Encoded: mac) else { return nil }
        let macKey = hkdf(Data(pending.code.utf8), salt: Data(req.id.utf8), info: "harbor-vault-link-mac")
        let said = Data(["res", req.id, req.pub, pub, iv, ct, String(at)].joined(separator: "|").utf8)
        guard HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: said, using: SymmetricKey(data: macKey)),
              let key = try? transportKey(pending.privateKey, peer: pub, code: pending.code, id: req.id),
              let raw = aesOpen(key, iv: iv, ct: ct, aad: "harbor-vault-link|\(req.id)|\(req.pub)|\(pub)")
        else { return nil }
        return raw.count == 32 ? raw : nil
    }

    /// Whether `request` was made by a device showing `code`.
    public static func matches(_ request: LinkRequest, code: String) -> Bool {
        guard let tag = Data(base64Encoded: request.mac) else { return false }
        let said = Data(["req", request.id, request.pub, request.name, String(request.at)].joined(separator: "|").utf8)
        let key = hkdf(Data(code.utf8), salt: Data(request.id.utf8), info: "harbor-vault-link-mac")
        return HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: said, using: SymmetricKey(data: key))
    }

    /// The vault key for the device that asked, which only the one showing `code` can open
    /// (vault-crypto.ts `answerLinkRequest`). Nil when the code isn't that request's.
    public static func answer(_ request: LinkRequest, code: String, raw: Data, now: Int) -> JSON.Object? {
        guard matches(request, code: code) else { return nil }
        let mine = P256.KeyAgreement.PrivateKey()
        let pub = mine.publicKey.x963Representation.base64EncodedString()
        guard let key = try? transportKey(mine, peer: request.pub, code: code, id: request.id) else { return nil }
        let sealed = aesSeal(key, raw, aad: "harbor-vault-link|\(request.id)|\(request.pub)|\(pub)")
        let tag = linkMac(code, request.id, ["res", request.id, request.pub, pub, sealed.iv, sealed.ct, String(now)]).base64EncodedString()
        return ["id": .string(request.id), "pub": .string(pub), "iv": .string(sealed.iv), "ct": .string(sealed.ct), "mac": .string(tag), "at": JSON(now)]
    }

    // MARK: Packing

    /// The sealed sections that grow are gzipped before sealing (sealed-section.ts `pack`).
    public static func gzip(_ text: String) -> Data {
        let plain = Data(text.utf8)
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff])
        out += (try? (plain as NSData).compressed(using: .zlib) as Data) ?? Data()
        for v in [crc32(plain), UInt32(truncatingIfNeeded: plain.count)] { withUnsafeBytes(of: v.littleEndian) { out += Data($0) } }
        return out
    }

    /// Nil when it is not gzip, or not whole.
    public static func gunzip(_ data: Data) -> String? {
        let d = [UInt8](data)
        guard d.count >= 18, d[0] == 0x1f, d[1] == 0x8b, d[2] == 8 else { return nil }
        var i = 10
        let flags = d[3]
        if flags & 4 != 0 { i += 2 + Int(d[i]) + Int(d[i + 1]) << 8 }
        for bit: UInt8 in [8, 16] where flags & bit != 0 {
            while i < d.count, d[i] != 0 { i += 1 }
            i += 1
        }
        if flags & 2 != 0 { i += 2 }
        guard i <= d.count - 8, let plain = try? (Data(d[i..<(d.count - 8)]) as NSData).decompressed(using: .zlib) as Data else { return nil }
        let crc = d[(d.count - 8)...].prefix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return crc == crc32(plain) ? String(decoding: plain, as: UTF8.self) : nil
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    private static func crc32(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { crcTable[Int(($0 ^ UInt32($1)) & 0xff)] ^ ($0 >> 8) } }
}
