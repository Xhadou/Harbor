import CryptoKit
import Foundation

/// The signature every update carries, as Tauri's updater makes and checks it: minisign, over the
/// archive's BLAKE2b digest, with the key and the signature file each wrapped in base64 once more.
public struct Minisign: Sendable {
    public enum Failure: Error, Equatable { case unreadableKey, unreadableSignature, otherKey, wrong }

    private let id: Data
    private let key: Curve25519.Signing.PublicKey

    /// `text`: the base64 of a minisign `.pub` file, as in tauri.conf.json.
    public init(publicKey text: String) throws(Failure) {
        guard let line = Self.lines(text)?.dropFirst().first, let raw = Data(base64Encoded: line), raw.count == 42, raw.prefix(2) == Data("Ed".utf8),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw.suffix(32)) else { throw .unreadableKey }
        id = Data(raw.dropFirst(2).prefix(8))
        self.key = key
    }

    /// Throws unless `signature`, a base64 `.sig` file, was made for exactly this file by this key.
    public func check(_ file: URL, signature text: String) throws {
        guard let lines = Self.lines(text), lines.count >= 4, let raw = Data(base64Encoded: lines[1]), raw.count == 74, raw.prefix(2) == Data("ED".utf8),
              lines[2].hasPrefix("trusted comment: "), let whole = Data(base64Encoded: lines[3]), whole.count == 64 else { throw Failure.unreadableSignature }
        guard Data(raw.dropFirst(2).prefix(8)) == id else { throw Failure.otherKey }
        let signature = Data(raw.suffix(64))
        let comment = Data(lines[2].dropFirst("trusted comment: ".count).utf8)
        guard key.isValidSignature(whole, for: signature + comment) else { throw Failure.wrong }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = Blake2b()
        while let part = try autoreleasepool(invoking: { try handle.read(upToCount: 1 << 20) }), !part.isEmpty { hash.update(part) }
        guard key.isValidSignature(signature, for: hash.finish()) else { throw Failure.wrong }
    }

    private static func lines(_ text: String) -> [String]? {
        Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)).map {
            String(decoding: $0, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        }
    }
}
