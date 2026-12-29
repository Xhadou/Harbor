import Testing
@testable import HarborKit

/// Which addon a row comes from: the Mac's homeRows.addonNames, in the profile's `home` document.
struct HomeRowsTests {
    @Test func offUnlessTurnedOn() {
        #expect(!addonNamesOn(nil))
        #expect(!addonNamesOn(homeRows))
        #expect(!addonNamesOn([addonNamesKey: .null]))
        #expect(addonNamesOn([addonNamesKey: true]))
    }

    @Test func theNameIsLeftOutWhereTheRowSaysItAlready() {
        #expect(addonLabel(title: "Popular movies", addon: " Cinemeta ") == "Cinemeta")
        #expect(addonLabel(title: "Trending · cinemeta", addon: "Cinemeta") == nil)
        #expect(addonLabel(title: "Your library", addon: nil) == nil)
        #expect(addonLabel(title: "Popular movies", addon: " ") == nil)
    }

    @Test func theMacsDefaultsAreAllOff() {
        #expect(homeRows.keys == ["order", "hidden", "renamed", "numerals", "heroSource", "customSources", "listRows", "playButtonSquare", "secondaryMoreInfo", "cwTop", "addonNames"])
        #expect(homeRows["addonNames"] == false)
        #expect(homeRows["heroSource"] == .null)
        #expect(homeRows["renamed"] == .object(JSON.Object()))
    }

    @Test func theMacsArrangementKeepsEveryOtherFieldWhenOneIsSet() {
        // What the vault does with a change: the stored document with the one field over it.
        let theirs: JSON.Object = ["order": ["a"], "cwTop": true, "newer": "kept"]
        let changed = theirs.setting([(addonNamesKey, true)])
        #expect(changed == ["order": ["a"], "cwTop": true, "newer": "kept", addonNamesKey: true])
        #expect(addonNamesOn(changed))
        #expect(homeRows.setting([(addonNamesKey, true)])["order"] == [])
    }

    @Test func caseIsIgnoredOneUnitAtATime() {
        #expect("ÉCOLE du Soir".containsIgnoringCase("école"))
        #expect(!"Strasse".containsIgnoringCase("ß"))
        #expect("abc".containsIgnoringCase(""))
        #expect(!"ab".containsIgnoringCase("abc"))
    }
}
