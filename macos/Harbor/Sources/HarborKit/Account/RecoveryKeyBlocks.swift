import Foundation

/// The account's recovery key as it is typed: four blocks of five, pasted whole or a block at a
/// time (recovery-key-input.tsx).
public struct RecoveryKeyBlocks: Equatable, Sendable {
    public static let count = 4
    public static let length = 5

    public var blocks: [String]
    public init() { blocks = Array(repeating: "", count: Self.count) }

    public var text: String { blocks.joined() }
    public var isWhole: Bool { blocks.allSatisfy { $0.count == Self.length } }

    static func clean(_ s: String) -> String { s.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    /// Tidies block `i` after it was typed or pasted into, what is too much for it going on into the
    /// next ones. The next block still to fill, or nil to stay.
    public mutating func settle(_ i: Int) -> Int? {
        let typed = Self.clean(blocks[i])
        guard typed.count > Self.length else {
            blocks[i] = typed
            return typed.count == Self.length ? blocks.indices.first { $0 > i && blocks[$0].count < Self.length } : nil
        }
        // A whole key goes in from the start, wherever it was pasted.
        return spread(typed, from: typed.count >= Self.count * Self.length ? 0 : i)
    }

    public mutating func paste(_ text: String) -> Int { spread(Self.clean(text), from: 0) }

    private mutating func spread(_ text: String, from: Int) -> Int {
        var rest = Substring(text)
        for i in from..<Self.count {
            blocks[i] = String(rest.prefix(Self.length))
            rest = rest.dropFirst(Self.length)
        }
        return blocks.firstIndex { $0.count < Self.length } ?? Self.count - 1
    }
}
