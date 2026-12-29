import Foundation
import Testing
@testable import HarborKit

struct AddonCatalogTests {
    private let official = """
        {"addons":[
          {"transportUrl":"https://v3-cinemeta.strem.io/manifest.json","transportName":"http",
           "manifest":{"id":"com.linvo.cinemeta","name":"Cinemeta","version":"3.0.12","description":"The official addon for movie and series catalogs"},
           "flags":{"official":true,"protected":true}},
          {"transportUrl":"https://opensubtitles.strem.io/manifest.json","transportName":"http",
           "manifest":{"id":"org.stremio.opensubtitles","name":"OpenSubtitles","version":"1.0.0","description":"Subtitles"},
           "flags":{"official":true}}
        ]}
        """

    private let community = """
        {"addons":[
          {"transportUrl":"https://torrentio.strem.fun/manifest.json","transportName":"http",
           "manifest":{"id":"com.stremio.torrentio.addon","name":"Torrentio","version":"0.0.15","description":"Provides torrent streams from scraped torrent providers.",
             "behaviorHints":{"configurable":true}}},
          {"transportUrl":"https://needs.example/manifest.json","transportName":"http",
           "manifest":{"id":"example.needs","name":"Needs setup","version":"1.0.0",
             "behaviorHints":{"configurable":true,"configurationRequired":true}}},
          {"transportUrl":"https://v3-cinemeta.strem.io/manifest.json","manifest":{"id":"com.linvo.cinemeta","name":"Cinemeta again"}},
          {"manifest":{"id":"no.address","name":"No address"}},
          "not an addon"
        ]}
        """

    private struct Offline: Error {}

    /// A server that answers each address ending in a key with its body, and a 500 (a throw) for the rest.
    private func serving(_ bodies: [String: String?]) -> @Sendable (String) async throws -> String {
        { url in
            guard let body = bodies.first(where: { url.hasSuffix($0.key) })?.value else { throw Offline() }
            return body
        }
    }

    @Test func parsesCatalogue() async throws {
        let got = await AddonCatalog.fetch(get: serving(["official.json": official, "community.json": community]))
        guard case .loaded(let list) = got else { Issue.record("not loaded"); return }
        // Official first, each addon once, nothing without an address.
        #expect(list.map(\.id) == ["com.linvo.cinemeta", "org.stremio.opensubtitles", "com.stremio.torrentio.addon", "example.needs"])
        #expect(list.map(\.official) == [true, true, false, false])
        let torrentio = list[2]
        #expect(torrentio.name == "Torrentio")
        #expect(torrentio.configurable)
        #expect(!torrentio.needsSetup)
        #expect(list[3].needsSetup)
        // What gets installed is the catalogue's descriptor, whole.
        #expect(AddonManager.urlOf(torrentio.descriptor) == "https://torrentio.strem.fun/manifest.json")
        // Installed ones are marked by the addon, whatever options their address carries.
        let installed: Set<String> = ["com.stremio.torrentio.addon"]
        #expect(list.map { $0.installedIn(installed) } == [false, false, true, false])
    }

    @Test func failureIsReported() async {
        let down: @Sendable (String) async throws -> String = { _ in throw Offline() }
        guard case .failed(let note) = await AddonCatalog.fetch(get: down) else { Issue.record("not failed"); return }
        #expect(note == "Stremio's catalogue can't be reached right now. Check the connection, then try again.")
        // A server error or a page that isn't the catalogue is a failure too, never an empty list.
        guard case .failed = await AddonCatalog.fetch(get: serving([:])) else { Issue.record("server error read as a catalogue"); return }
        guard case .failed = await AddonCatalog.fetch(get: serving(["official.json": "<html>", "community.json": "{}"])) else { Issue.record("a page read as a catalogue"); return }
        // One half reached still shows that half.
        guard case .loaded(let half) = await AddonCatalog.fetch(get: serving(["official.json": official])) else { Issue.record("half not shown"); return }
        #expect(half.count == 2)
    }

    @Test func aCatalogueWithNoAddonsIsEmptyNotFailed() async {
        guard case .loaded(let none) = await AddonCatalog.fetch(get: serving(["official.json": #"{"addons":[]}"#, "community.json": #"{"addons":[]}"#])) else {
            Issue.record("not loaded")
            return
        }
        #expect(none.isEmpty)
    }

    private func described(_ description: String) throws -> String {
        let text = #"{"addons":[{"transportUrl":"https://a.example/manifest.json","manifest":{"id":"a","name":"A","description":\#(JSON.string(description).serialized)}}]}"#
        return try AddonCatalog.parse(text, official: false)[0].description
    }

    @Test func aRowsLineIsTheFirstSentence() throws {
        #expect(try described("Provides streams. Also much more.") == "Provides streams.")
        #expect(try described("  Many   spaces\n and\tlines!  Then more") == "Many spaces and lines!")
        #expect(try described("Is it? Yes") == "Is it?")
        // A full stop inside a word isn't an end.
        #expect(try described("Version 1.2 of the addon") == "Version 1.2 of the addon")
        #expect(try described("No stop at all") == "No stop at all")
        #expect(try described("") == "")
        #expect(try described("...") == "...")
        // Longer than a line and a half: cut at a word, with an ellipsis.
        let long = String(repeating: "word ", count: 40)
        let cut = try described(long)
        #expect(cut.hasSuffix("…"))
        #expect(cut == Array(repeating: "word", count: 21).joined(separator: " ") + "…")
        // Exactly 110 stays whole.
        let exact = String(repeating: "a", count: 110)
        #expect(try described(exact) == exact)
        // One unbroken word has no space to cut at: it is cut where it stands.
        #expect(try described(exact + "b") == String(repeating: "a", count: 108) + "…")
    }

    @Test func notACatalogueThrows() {
        #expect(throws: (any Error).self) { try AddonCatalog.parse("[]", official: true) }
        #expect(throws: (any Error).self) { try AddonCatalog.parse(#"{"addons":{}}"#, official: true) }
        #expect(throws: (any Error).self) { try AddonCatalog.parse("nope", official: true) }
        #expect((try? AddonCatalog.parse(#"{"addons":[]}"#, official: true))?.isEmpty == true)
    }
}
