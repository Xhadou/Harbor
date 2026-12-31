import Foundation
import Testing
@testable import HarborKit

struct JSONTests {
    @Test func keepsWhatItReads() throws {
        let text = #"{"b":1.50,"a":[true,null,-2e3,"x\"\\\n"],"z":{"k":12345678901234567890}}"#
        #expect(try JSON(parsing: text).serialized == text)
    }

    @Test func editsOneFieldAndLeavesTheRest() throws {
        var o = try JSON(parsing: #"{"first":1,"unknown":{"x":[1]},"last":2}"#).object!
        o["first"] = "changed"
        o["last"] = nil
        o["new"] = 3
        #expect(JSON.object(o).serialized == #"{"first":"changed","unknown":{"x":[1]},"new":3}"#)
    }

    @Test func readsEscapes() throws {
        #expect(try JSON(parsing: #""\u00e9 \ud83d\ude00 \/ \ud83d!""#).string == "é 😀 / \u{FFFD}!")
        #expect(try JSON(parsing: "\"क😀\"").string == "क😀")
    }

    @Test func numbersAsJavaScriptWritesThem() {
        #expect(JSON(2.0).serialized == "2")
        #expect(JSON(0.5).serialized == "0.5")
        #expect(JSON(Double.nan) == .null)
        #expect(JSON.number("3.0").int == 3)
        #expect(JSON.number("3.5").int == nil)
    }

    @Test(arguments: ["", "{", "[1,]", "{\"a\"}", "tru", "01x", "\"open", "1 2", "[1}", "\"\\u12\"", "-", "1."])
    func refusesWhatIsNotJSON(_ text: String) {
        #expect(throws: JSON.SyntaxError.self) { try JSON(parsing: text) }
    }

    /// Signed and sealed data hangs on this text: it must be what the plain way of writing gives.
    @Test func writesByteForByteAsThePlainWayDoes() throws {
        let ascii = String((0..<128).map { Character(Unicode.Scalar(UInt8($0))) })
        var texts = ["", "\"", "\\", "a\r\nb", "é e\u{301} क 😀 \u{2028}\u{2029}\u{7f}\u{FFFD}\u{FEFF}", "\"\u{301}", "\n\u{301}", ascii]
        texts += (0..<128).map { "x\(Character(Unicode.Scalar(UInt8($0))))y" }
        // Half a surrogate pair, as only a bridged string can hold.
        texts.append(NSString(characters: [0x61, 0xD800, 0x62], length: 3) as String)
        let numbers = ["0", "-0", "1.50", "-2e3", "1E+400", "12345678901234567890"].map { JSON.number($0) }
        var values: [JSON] = [.null, true, false, [], .object(JSON.Object()), .array(numbers), JSON(0.1), JSON(1e300), JSON(Int.min)]
        values += texts.map { .string($0) }
        values.append(.object(JSON.Object(texts.map { ($0, .string($0)) })))
        values.append(.array(values))
        let files = FileManager.default.enumerator(at: Bundle.module.resourceURL!, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        let fixtures = files.filter { $0.pathExtension == "json" }.compactMap { try? JSON(parsing: Data(contentsOf: $0)) }
        #expect(!fixtures.isEmpty)
        for v in values + fixtures {
            let plain = Array(Self.plain(v).utf8)
            #expect(Array(v.serialized.utf8) == plain)
            #expect([UInt8](v.data) == plain)
        }
    }

    /// The writer as it was.
    private static func plain(_ v: JSON) -> String {
        func quote(_ s: String) -> String {
            var out = "\""
            for u in s.unicodeScalars {
                switch u {
                case "\"": out += "\\\""
                case "\\": out += "\\\\"
                case "\n": out += "\\n"
                case "\r": out += "\\r"
                case "\t": out += "\\t"
                case "\u{8}": out += "\\b"
                case "\u{c}": out += "\\f"
                case _ where u.value < 0x20:
                    let hex = String(u.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                default: out.unicodeScalars.append(u)
                }
            }
            return out + "\""
        }
        switch v {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return n
        case .string(let s): return quote(s)
        case .array(let a): return "[" + a.map(plain).joined(separator: ",") + "]"
        case .object(let o): return "{" + o.keys.map { quote($0) + ":" + plain(o[$0]!) }.joined(separator: ",") + "}"
        }
    }

    @Test func refusesEndlessNesting() {
        #expect(throws: JSON.SyntaxError.self) { try JSON(parsing: String(repeating: "[", count: 100_000)) }
    }

    @Test func orderDoesNotMatterToEquality() throws {
        #expect(try JSON(parsing: #"{"a":1,"b":2}"#) == JSON(parsing: #"{"b":2,"a":1}"#))
    }
}
