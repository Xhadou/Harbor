import Synchronization

/// Where small settings are kept between launches (the TV app's SharedPreferences): text under a key.
public protocol Store: Sendable {
    func string(_ key: String) -> String?
    func set(_ value: String, for key: String)
    func remove(_ key: String)
}

/// A store that forgets when it goes, for tests and for what need not outlive the run.
public final class MemoryStore: Store {
    private let values = Mutex<[String: String]>([:])

    public init(_ initial: [String: String] = [:]) { values.withLock { $0 = initial } }

    public func string(_ key: String) -> String? { values.withLock { $0[key] } }
    public func set(_ value: String, for key: String) { values.withLock { $0[key] = value } }
    public func remove(_ key: String) { values.withLock { _ = $0.removeValue(forKey: key) } }
}
