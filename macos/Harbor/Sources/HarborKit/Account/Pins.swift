import CryptoKit
import Foundation

/// profile-password.ts, so a PIN set on the Mac opens here and the other way round: the hex
/// SHA-256 of "harbor-profile-v1|<pin>".
public func pinHash(_ pin: String) -> String {
    SHA256.hash(data: Data("harbor-profile-v1|\(pin)".utf8)).map { String(format: "%02x", $0) }.joined()
}

/// A PIN as it travels in a profile's vault: its hash (nil: taken off) and when it was changed.
public struct SharedPin: Hashable, Sendable {
    public var t: Int
    public var hash: String?

    public init(t: Int, hash: String?) { self.t = t; self.hash = hash }

    public var json: JSON.Object { ["t": JSON(t), "v": hash.map(JSON.string) ?? .null] }

    /// As the Mac's: with the same time, one of the two wins on every device.
    public func newerThan(_ other: SharedPin?) -> Bool {
        guard let other else { return true }
        return t > other.t || (t == other.t && other.hash.orEmpty.isBefore(hash.orEmpty))
    }

    /// The vault's `pin` or `parentPin`; nil when the profile never had one.
    public static func of(_ vault: JSON?, _ field: String) -> SharedPin? {
        guard let o = vault?.object?[field]?.object, let t = o["t"]?.looseInt else { return nil }
        return SharedPin(t: t, hash: o["v"]?.string)
    }
}
