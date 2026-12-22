import Testing
@testable import HarborKit

/// What a search in Settings finds, and what comes first.
struct SettingsSearchTests {
    private let labels = ["Subtitles", "Subtitle size", "Skip intros automatically", "Volume boost", "Clear caches", "Harbor account", "Skip button"]
    private func found(_ q: String) -> [String] {
        SettingsSearch(labels.map { SettingsSearch.Entry(label: $0, words: $0 == "Harbor account" ? ["Sign out", "recovery key"] : []) }).matches(q).map { labels[$0] }
    }

    @Test func theNameItselfComesFirst() {
        #expect(found("subtitle") == ["Subtitles", "Subtitle size"])
        #expect(found("skip").first == "Skip button")
        #expect(found("").isEmpty && found("  ").isEmpty)
    }

    @Test func otherWordsAndMisspellings() {
        #expect(found("closed captions").first == "Subtitles")
        #expect(found("captoins").contains("Subtitles"))
        #expect(found("erase").contains("Clear caches"))
        #expect(found("how do i log out").contains("Harbor account"))
        #expect(found("skp intro") == ["Skip intros automatically"])
        #expect(found("zebra").isEmpty)
    }

    @Test func accentsDontMatter() {
        #expect(SettingsSearch([.init(label: "Qualité vidéo")]).matches("qualite video") == [0])
        #expect(SettingsSearch([.init(label: "الترجمة")]).matches("الترجمة") == [0])
    }

    @Test func distances() {
        #expect(SettingsSearch.distance("abcd", "abdc", 2) == 1)
        #expect(SettingsSearch.distance("abcd", "xyzw", 2) == 3)
    }
}
