import Testing
@testable import HarborKit

@Suite struct ColourMixTests {
    @Test func everyPresetComesBackAsItWas() {
        for c in profileColours.map(\.hex) + AvatarCatalogue.cutOutColours + ["#000000", "#ffffff", "#ff0000", "#00ff00", "#0000ff", "#010203", "#808080"] {
            #expect(ColourMix(c).hex == c)
        }
    }

    @Test func hueGoesAllTheWayRound() {
        #expect(ColourMix(hue: 0, saturation: 1, brightness: 1).hex == "#ff0000")
        #expect(ColourMix(hue: 360, saturation: 1, brightness: 1).hex == "#ff0000")
        #expect(ColourMix(hue: 120, saturation: 1, brightness: 1).hex == "#00ff00")
        #expect(ColourMix(hue: 400, saturation: 2, brightness: -1) == ColourMix(hue: 360, saturation: 1, brightness: 0))
    }

    @Test func onlyAWholeColourIsTaken() {
        #expect(ColourMix.whole(" 7DD3FC ") == "#7dd3fc")
        #expect(ColourMix.whole("#7dd3f") == nil)
        #expect(ColourMix.whole("#7dd3fg") == nil)
    }

    @Test func blackKeepsWhereTheHueStood() {
        let blue = ColourMix("#0000ff")
        #expect(blue.follow("#000000").hue == blue.hue)
        #expect(blue.follow("#000000").saturation == 1)
        #expect(blue.follow("#ff0000").hue == 0)
    }
}
