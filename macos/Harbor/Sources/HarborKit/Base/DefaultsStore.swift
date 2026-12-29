import Foundation

/// A `Store` over the app's own defaults domain (its bundle id), for what isn't secret.
public final class DefaultsStore: Store, @unchecked Sendable {
    // UserDefaults is documented as thread-safe.
    private let defaults: UserDefaults
    private let prefix: String

    /// `prefix` keeps the store's keys apart from the system's own entries in the same domain.
    public init(_ defaults: UserDefaults = .standard, prefix: String = "harbor.") {
        self.defaults = defaults
        self.prefix = prefix
    }

    public func string(_ key: String) -> String? { defaults.string(forKey: prefix + key) }
    public func set(_ value: String, for key: String) { defaults.set(value, forKey: prefix + key) }
    public func remove(_ key: String) { defaults.removeObject(forKey: prefix + key) }

    public var keys: [String] {
        defaults.dictionaryRepresentation().keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil }
    }
}
