import Testing
@testable import HarborKit

struct PlayNextTests {
    private func item(_ id: String, _ type: String, _ name: String, video: String? = nil) -> LibItem {
        LibItem(id: id, name: name, type: type, state: LibState(videoId: video))
    }

    @Test func aTitleLinkCarriesTypeIdNameAndTheEpisode() {
        let link = PlayNext.link(item("tt0944947", "series", "Game of Thrones: Part 1", video: "tt0944947:1:2"))
        #expect(link == "harbor-tv://title/series/tt0944947?name=Game%20of%20Thrones%3A%20Part%201&video=tt0944947%3A1%3A2")
        #expect(PlayNext.parse(link) == TitleLink(type: "series", id: "tt0944947", name: "Game of Thrones: Part 1", videoId: "tt0944947:1:2"))
    }

    @Test func theTitlesOwnIdIsNotAnEpisode() {
        let link = PlayNext.link(item("tt1", "movie", "Up", video: "tt1"))
        #expect(link == "harbor-tv://title/movie/tt1?name=Up")
        #expect(PlayNext.parse(link) == TitleLink(type: "movie", id: "tt1", name: "Up", videoId: nil))
    }

    @Test func whatNeedsEscapingIsEscapedAsAndroidDoes() {
        let link = PlayNext.link(item("kitsu:7", "series", "Café & Co/ 100% +1 ~'()*!._-"))
        #expect(link == "harbor-tv://title/series/kitsu%3A7?name=Caf%C3%A9%20%26%20Co%2F%20100%25%20%2B1%20~'()*!._-")
        #expect(PlayNext.parse(link)?.name == "Café & Co/ 100% +1 ~'()*!._-")
        #expect(PlayNext.parse(link)?.id == "kitsu:7")
    }

    @Test func otherAddressesAreNotOurs() {
        #expect(PlayNext.parse(nil) == nil)
        #expect(PlayNext.parse("https://title/movie/tt1") == nil)
        #expect(PlayNext.parse("harbor-tv://other/movie/tt1") == nil)
        #expect(PlayNext.parse("harbor-tv://title/movie") == nil)
        #expect(PlayNext.parse("harbor-tv://title/movie/tt1/extra") == nil)
        #expect(PlayNext.parse("harbor-tv:title/movie/tt1") == nil)
        #expect(PlayNext.parse("no scheme at all") == nil)
    }

    @Test func aMissingNameIsEmptyAndPlusInAValueIsASpace() {
        #expect(PlayNext.parse("harbor-tv://title/movie/tt1")?.name == "")
        #expect(PlayNext.parse("harbor-tv://title/movie/tt1?name=a+b&video=")?.name == "a b")
        #expect(PlayNext.parse("harbor-tv://title/movie/tt1?name=a+b&video=")?.videoId == "")
        #expect(PlayNext.parse("harbor-tv://title//movie///tt1?name=x#frag")?.id == "tt1")
        #expect(PlayNext.parse("harbor-tv://title/movie/a%2Bb+c")?.id == "a+b+c")
    }
}
