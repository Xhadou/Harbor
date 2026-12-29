import Foundation

/// Reading a value as the TV app's parser did: kotlinx.serialization with `isLenient` and
/// `coerceInputValues`, and the `contentOrNull`/`longOrNull` family on primitives, which look at the
/// text of a value and not at whether it was quoted. A value of the wrong kind is `nil`.
extension JSON {
    /// `booleanOrNull`: the words true and false, quoted or not.
    public var looseBool: Bool? {
        switch self {
        case .bool(let b): b
        case .string(let s): s == "true" ? true : (s == "false" ? false : nil)
        default: nil
        }
    }

    /// `longOrNull`: a whole number, as a number or as text.
    public var looseInt: Int? {
        switch self {
        case .number: int
        case .string(let s): Int(s)
        default: nil
        }
    }

    /// `intOrNull`: a whole number that fits 32 bits.
    var looseInt32: Int? { looseInt.flatMap { Int32(exactly: $0) != nil ? $0 : nil } }

    /// `doubleOrNull`: a number, as a number or as text.
    public var looseDouble: Double? {
        switch self {
        case .number(let n): Double(n)
        case .string(let s): Num.double(s)
        default: nil
        }
    }

    /// `longOrNull ?: doubleOrNull?.toLong()`: a time, which some writers give with a fraction.
    var millis: Int? {
        switch self {
        case .number, .string: looseInt ?? looseDouble.map { Int(kotlin: $0) }
        default: nil
        }
    }

    /// `contentOrNull?.takeIf { it.isNotBlank() }`.
    var content: String? { text?.nilIfBlank }
}

extension Optional where Wrapped == JSON {
    var text: String? { self?.text }
    var content: String? { self?.content }
    var millis: Int? { self?.millis }
    var looseBool: Bool? { self?.looseBool }
    var looseInt: Int? { self?.looseInt }
    var looseInt32: Int? { self?.looseInt32 }
    var looseDouble: Double? { self?.looseDouble }
    var object: JSON.Object? { self?.object }
    var array: [JSON]? { self?.array }
}

extension JSON.Object {
    /// `[key]?.contentOrNull`
    func text(_ key: String) -> String? { self[key]?.text }
    /// `[key]?.contentOrNull?.takeIf { it.isNotBlank() }`
    func content(_ key: String) -> String? { self[key]?.content }
    func object(_ key: String) -> JSON.Object? { self[key]?.object }
    func array(_ key: String) -> [JSON]? { self[key]?.array }

    /// A field of a model: the key, if it holds a value of the kind; anything else is the default.
    func string(_ key: String) -> String? { self[key]?.text }
    func int(_ key: String) -> Int? { self[key]?.looseInt }
    func int32(_ key: String) -> Int? { self[key]?.looseInt32 }
    func bool(_ key: String) -> Bool? { self[key]?.looseBool }
    func double(_ key: String) -> Double? { self[key]?.looseDouble }
    public func strings(_ key: String) -> [String]? { self[key]?.array.map { $0.compactMap(\.text) } }

    /// The same object with `pairs` set over it, new keys last.
    func setting(_ pairs: [(String, JSON)]) -> JSON.Object {
        var o = self
        for (k, v) in pairs { o[k] = v }
        return o
    }

    /// The same object without `keys`.
    func removing(_ keys: some Sequence<String>) -> JSON.Object {
        var o = self
        for k in keys { o[k] = nil }
        return o
    }
}

extension JSON {
    /// `JsonPrimitive(Long)`
    init(_ v: Int?) { self = v.map { .number(String($0)) } ?? .null }
}

extension JSON.Object: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSON)...) { self.init(elements) }
}
