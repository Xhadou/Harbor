import Foundation

/// For each character, the others a case-insensitive pattern treats as the same one. The classes come from
/// JavaScript itself (see JSCaseTables), because they are not simply "its lower case and its upper case":
/// the final sigma, the Kelvin sign and the long s all join letters that are not their case partners.
enum JSCaseClasses {
    static let canonicalized = build(JSCaseTables.canonicalized)
    static let folded = build(JSCaseTables.folded)

    private static func build(_ table: String) -> [UInt32: [UInt32]] {
        var out: [UInt32: [UInt32]] = [:]
        for cls in table.split(separator: ",") {
            let members = cls.split(separator: " ").compactMap { UInt32($0, radix: 16) }
            for m in members { out[m] = members.filter { $0 != m } }
        }
        return out
    }
}
