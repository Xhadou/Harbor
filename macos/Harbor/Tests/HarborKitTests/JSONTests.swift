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

    @Test func refusesEndlessNesting() {
        #expect(throws: JSON.SyntaxError.self) { try JSON(parsing: String(repeating: "[", count: 100_000)) }
    }

    @Test func orderDoesNotMatterToEquality() throws {
        #expect(try JSON(parsing: #"{"a":1,"b":2}"#) == JSON(parsing: #"{"b":2,"a":1}"#))
    }
}
