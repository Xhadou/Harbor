import Synchronization

/// Where small settings are kept between launches (the TV app's SharedPreferences): text under a key.
public protocol Store: Sendable {
    func string(_ key: String) -> String?
    func set(_ value: String, for key: String)
    func remove(_ key: String)
    /// Every key held, in no particular order (`SharedPreferences.all.keys`).
    var keys: [String] { get }
    /// Whether what is set now is kept. A locked phone's keychain takes nothing, and what may be asked for only once
    /// (a renewed sign-in) isn't asked for then.
    var keeps: Bool { get }
}

extension Store {
    public var keeps: Bool { true }
}

/// A store that forgets when it goes, for tests and for what need not outlive the run.
public final class MemoryStore: Store {
    private let values = Mutex<[String: String]>([:])

    public init(_ initial: [String: String] = [:]) { values.withLock { $0 = initial } }

    public func string(_ key: String) -> String? { values.withLock { $0[key] } }
    public func set(_ value: String, for key: String) { values.withLock { $0[key] = value } }
    public func remove(_ key: String) { values.withLock { _ = $0.removeValue(forKey: key) } }
    public var keys: [String] { values.withLock { Array($0.keys) } }
}

/// A value behind a lock that closures can share: `Mutex` itself can't be captured.
public final class Locked<Value: Sendable>: Sendable {
    private let m: Mutex<Value>
    public init(_ value: Value) { m = Mutex(value) }
    public func withLock<R>(_ body: (inout Value) -> R) -> R { m.withLock { body(&$0) } }
}
