import Testing
@testable import HarborKit

struct NumbersTests {
    @Test func doublesAreReadAsJavaReadsThem() {
        #expect(Num.double("8.2") == 8.2)
        #expect(Num.double(" 3 ") == 3)
        #expect(Num.double("1.5f") == 1.5)
        #expect(Num.double("2d") == 2)
        #expect(Num.double(".5") == 0.5)
        #expect(Num.double("1e3") == 1000)
        #expect(Num.double("-0")?.sign == .minus)
        #expect(Num.double("NaN")?.isNaN == true)
        #expect(Num.double("-Infinity") == -.infinity)
        #expect(Num.double("0x1.8p1") == 3)
        #expect(Num.double("N/A") == nil)
        #expect(Num.double("") == nil)
        #expect(Num.double("inf") == nil)
        #expect(Num.double("nan") == nil)
        #expect(Num.double("1,5") == nil)
        #expect(Num.double("٣") == nil)
    }

    @Test func halvesRoundUp() {
        #expect(Num.javaRound(2.5) == 3)
        #expect(Num.javaRound(-2.5) == -2)
        #expect(Num.javaRound(83.6) == 84)
    }

    @Test func oneDecimalRoundsTheShortestDecimalHalfUp() {
        #expect(Num.oneDecimal(8.35) == "8.4")
        #expect(Num.oneDecimal(8.25) == "8.3")
        #expect(Num.oneDecimal(0) == "0.0")
        #expect(Num.oneDecimal(-1.25) == "-1.3")
        #expect(Num.oneDecimal(10) == "10.0")
    }

    @Test func kotlinConversionsSaturateAndWrap() {
        #expect(Int(kotlin: .nan) == 0)
        #expect(Int(kotlin: 1e30) == Int.max)
        #expect(Int(kotlinInt: 1e12) == Int(Int32.max))
        #expect(Int(kotlinInt: -1e12) == Int(Int32.min))
        #expect(4_294_967_297.wrappedToInt32 == 1)
    }
}
