import Foundation
import Testing
@testable import HarborKit

/// What a link from outside is, as deep-link.ts reads it.
@Suite struct OpenedLinkTests {
    @Test func titles() {
        #expect(OpenedLink("stremio://detail/movie/tt0111161") == .title(SharedTitle(type: "movie", id: "tt0111161"), video: nil))
        #expect(OpenedLink("stremio:///detail/series/tt0903747/tt0903747%3A1%3A2") == .title(SharedTitle(type: "series", id: "tt0903747"), video: "tt0903747:1:2"))
        #expect(OpenedLink("harbor://detail/series/kitsu%3A12") == .title(SharedTitle(type: "series", id: "kitsu:12"), video: nil))
        #expect(OpenedLink("harbor://detail/person/287") == .person(287))
        #expect(OpenedLink("loaf://detail/person/287") == .person(287))
        #expect(OpenedLink("Loaf://detail/series/kitsu%3A12") == OpenedLink("harbor://detail/series/kitsu%3A12"))
        #expect(OpenedLink(SharedTitle(type: "sports", id: "espn:EPL:4017").address) == .match("espn:EPL:4017"))
        for gone in ["harbor://detail/person/x", "harbor://detail/manga/1", "harbor://detail/movie", "stremio://detail/ebook/2"] {
            if case .title? = OpenedLink(gone) { Issue.record("\(gone) opens nothing") }
        }
    }

    @Test func oneselfToEdit() {
        for link in ["harbor://profile", "harbor://profile/edit", "harbor://profile?edit=1", "loaf://profile"] { #expect(OpenedLink(link) == .ownProfile) }
        #expect(OpenedLink("harbor://profiles.example/manifest.json") == .addon("stremio://profiles.example/manifest.json"))
    }

    @Test func addons() {
        #expect(OpenedLink("stremio://addon.example/key/manifest.json") == .addon("stremio://addon.example/key/manifest.json"))
        #expect(OpenedLink("stremio://addon.example/manifest.json?a=b") == .addon("stremio://addon.example/manifest.json?a=b"))
        #expect(OpenedLink("harbor://addon.example/manifest.json") == .addon("stremio://addon.example/manifest.json"))
        for other in ["harbor-mac://mal?code=a", "harbor://music/x/manifest.json", "loaf://music/x/manifest.json", "harbor://together", "loaf://together", "harbor://list/a/b", "https://addon.example/manifest.json", "file:///etc/hosts", ""] {
            #expect(OpenedLink(other) == nil, "\(other)")
        }
    }

    @Test func parties() {
        let link = "harbor://together?harbor-relay=wss%3A%2F%2Frelay.example&harbor-room=ABCDEF"
        #expect(OpenedLink(link) == (RoomLink(link) == nil ? nil : .party(link)))
    }

    @Test func files() {
        #expect(OpenedLink(URL(filePath: "/tmp/A film.2020.MKV")) == .video(URL(filePath: "/tmp/A film.2020.MKV")))
        #expect(OpenedLink(URL(filePath: "/tmp/notes.txt")) == nil)
    }
}
