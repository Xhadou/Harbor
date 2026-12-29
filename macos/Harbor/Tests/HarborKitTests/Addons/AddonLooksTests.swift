import Testing
@testable import HarborKit

struct AddonLooksTests {
    @Test func theKnownOnesAreRecognised() {
        func file(_ id: String, _ name: String = "") -> String? { AddonLooks.file(id: id, name: name) }
        #expect(file("com.stremio.torrentio.addon") == "torrentio")
        #expect(file("tb-library") == "torbox")
        #expect(file("x", "My TorBox search") == "torbox")
        #expect(file("rd-library") == "realdebrid")
        #expect(file("x", "Real-Debrid catalog") == "realdebrid")
        #expect(file("x", "Comet | RD") == "comet")
        #expect(file("x", "Halley's comet") == nil)
        #expect(file("org.stremio.opensubtitlesv3") == "opensubtitles")
        #expect(file("org.stremio.local") == "local-files")
        #expect(file("org.example", "Something") == nil)
    }

    @Test func itsOwnPictureComesFirst() {
        let ours: (String) -> String? = { "file:///\($0).png" }
        #expect(AddonLooks.pictures(id: "torrentio", name: "", logo: "https://a/l.png", at: ours) == ["https://a/l.png", "file:///torrentio.png"])
        #expect(AddonLooks.pictures(id: "torrentio", name: "", logo: nil, at: ours) == ["file:///torrentio.png"])
        #expect(AddonLooks.pictures(id: "x", name: "MediaFusion", logo: "https://a/l.png", at: ours) == ["file:///mediafusion.png"])
        #expect(AddonLooks.pictures(id: "x", name: "Other", logo: nil, at: ours).isEmpty)
    }

    @Test func aWordmarkNeedsRoom() {
        #expect(!AddonLooks.fits(width: 600, height: 150, size: 48))
        #expect(!AddonLooks.fits(width: 100, height: 400, size: 48))
        #expect(AddonLooks.fits(width: 600, height: 150, size: 56))
        #expect(AddonLooks.fits(width: 300, height: 200, size: 19))
    }

    @Test func theTileIsAlwaysTheSame() {
        #expect(AddonLooks.letter("  ember ") == "E")
        #expect(AddonLooks.letter("") == "?")
        #expect(AddonLooks.colours(id: "a", name: "x") == AddonLooks.colours(id: "a", name: "y"))
        // "a" is 97: 97 % 8 = 1.
        #expect(AddonLooks.colours(id: "a", name: "") == (0x7EB6FF, 0x3A6FB8))
        #expect(AddonLooks.colours(id: "", name: "ab") == (0x7EB6FF, 0x3A6FB8))
    }

    @Test func hostedElsewhere() {
        func at(_ id: String, _ name: String = "", _ url: String = "") -> String? { AddonLooks.hostedElsewhere(id: id, name: name, url: url)?.absoluteString }
        #expect(at("stremio.comet.fast") == "https://store.elfhosted.com/product/comet/")
        #expect(at("x", "AIO Streams") == "https://store.elfhosted.com/product/aiostreams/")
        #expect(at("x", "y", "https://webstreamr.example.org/manifest.json") == "https://store.elfhosted.com/product/webstreamr/")
        #expect(at("x", "Nuvio") == "https://store.elfhosted.com/product/nuvio-streams/")
        #expect(at("org.stremio.torrentio", "Torrentio") == nil)
        #expect(at("") == nil)
    }
}
