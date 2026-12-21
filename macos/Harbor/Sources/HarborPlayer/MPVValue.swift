import CMpv

/// A property value read out of mpv, copied into Swift so it can leave mpv's thread.
public enum MPVValue: Hashable, Sendable {
    case none
    case flag(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([MPVValue])
    case map([String: MPVValue])

    init(_ node: mpv_node) {
        switch node.format {
        case MPV_FORMAT_STRING, MPV_FORMAT_OSD_STRING:
            self = node.u.string.map { .string(String(cString: $0)) } ?? .none
        case MPV_FORMAT_FLAG: self = .flag(node.u.flag != 0)
        case MPV_FORMAT_INT64: self = .int(node.u.int64)
        case MPV_FORMAT_DOUBLE: self = .double(node.u.double_)
        case MPV_FORMAT_NODE_ARRAY:
            guard let list = node.u.list?.pointee, let values = list.values else { self = .array([]); return }
            self = .array((0..<Int(list.num)).map { MPVValue(values[$0]) })
        case MPV_FORMAT_NODE_MAP:
            guard let list = node.u.list?.pointee, let values = list.values, let keys = list.keys else { self = .map([:]); return }
            var map: [String: MPVValue] = [:]
            for i in 0..<Int(list.num) {
                if let key = keys[i] { map[String(cString: key)] = MPVValue(values[i]) }
            }
            self = .map(map)
        default: self = .none
        }
    }

    public var bool: Bool? { if case .flag(let b) = self { b } else { nil } }
    public var string: String? { if case .string(let s) = self { s } else { nil } }
    public var array: [MPVValue]? { if case .array(let a) = self { a } else { nil } }
    public var map: [String: MPVValue]? { if case .map(let m) = self { m } else { nil } }

    /// Numbers come as int64 or double depending on the property; either reads as a Double.
    public var double: Double? {
        switch self {
        case .double(let d): d
        case .int(let i): Double(i)
        default: nil
        }
    }

    public var int: Int? {
        switch self {
        case .int(let i): Int(i)
        case .double(let d) where d.isFinite: Int(d)
        default: nil
        }
    }

    public subscript(key: String) -> MPVValue { map?[key] ?? .none }
}
