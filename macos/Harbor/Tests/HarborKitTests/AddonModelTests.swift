import CryptoKit
import Foundation
import Testing
@testable import HarborKit

struct AddonModelTests {
    private func read(_ json: String) throws -> Addon? {
        Stremio.addonOf(try #require(try JSON(parsing: json).object))
    }

    private let full = """
        {"transportUrl":"https://torrentio.strem.fun/opts=1/manifest.json","transportName":"http",
         "manifest":{"id":"x","name":"Torrentio","types":["movie","series"],"idPrefixes":["tt"],
          "resources":["catalog",{"name":"stream","types":["movie"]},{"name":"meta","idPrefixes":["kitsu:"]},{"name":"subtitles","types":["series"],"idPrefixes":["tt","tmdb:"]}],
          "catalogs":[
            {"type":"movie","id":"top","name":"Popular","extra":[{"name":"genre","options":["Action","Sci-Fi"]},{"name":"skip"}]},
            {"type":"movie","id":"search","name":"Search","extra":[{"name":"search","isRequired":true}]},
            {"type":"series","id":"ids","extraRequired":["lookup"]},
            {"type":"series","id":"loose","extra":[{"name":"genre","isRequired":"false"}]},
            {"id":"no-type"},
            "junk"
          ]}}
        """

    @Test func readsAnAddonDescriptor() throws {
        let a = try #require(try read(full))
        #expect(a.base == "https://torrentio.strem.fun/opts=1")
        #expect(a.name == "Torrentio")
        #expect(a.catalogs.map(\.id) == ["top", "search", "ids", "loose"])
        #expect(a.catalogs[0] == Catalog(type: "movie", id: "top", name: "Popular", genres: ["Action", "Sci-Fi"], browsable: true))
        // A catalog that insists on an extra is no row.
        #expect(a.catalogs.map(\.browsable) == [true, false, false, true])
        #expect(a.catalogs[2].name == "")
        #expect(a.catalogs[3].genres == [])
    }

    @Test func servesByResourceTypeAndPrefix() throws {
        let a = try #require(try read(full))
        // A resource named as a bare word takes the addon's types and prefixes.
        #expect(a.serves("catalog", type: "movie", id: "tt1"))
        #expect(a.serves("catalog", type: "series", id: "tt1"))
        #expect(!a.serves("catalog", type: "anime", id: "tt1"))
        #expect(!a.serves("catalog", type: "movie", id: "kitsu:1"))
        // An object takes its own types and the addon's prefixes, or the other way about.
        #expect(a.serves("stream", type: "movie", id: "tt1"))
        #expect(!a.serves("stream", type: "series", id: "tt1"))
        #expect(!a.serves("meta", type: "anime", id: "kitsu:1"))
        #expect(a.serves("meta", type: "movie", id: "kitsu:1"))
        #expect(!a.serves("meta", type: "movie", id: "tt1"))
        #expect(a.serves("subtitles", type: "series", id: "tmdb:tv:1"))
        #expect(!a.serves("addon_catalog", type: "movie", id: "tt1"))
    }

    @Test func noTypesOrPrefixesMeansEverything() throws {
        let a = try #require(try read(#"{"transportUrl":"https://a.example/manifest.json","manifest":{"resources":["stream"]}}"#))
        #expect(a.name == "Addon")
        #expect(a.base == "https://a.example")
        #expect(a.serves("stream", type: "anything", id: "at all"))
        // The text of an id is compared as written: a name with a combining mark is not the plain one.
        let b = try #require(try read(#"{"transportUrl":"u","manifest":{"resources":[{"name":"stream","types":["caf\u00e9"]}]}}"#))
        #expect(b.serves("stream", type: "caf\u{e9}", id: ""))
        #expect(!b.serves("stream", type: "cafe\u{301}", id: ""))
    }

    @Test func anUnreadableDescriptorIsNoAddon() throws {
        #expect(try read(#"{"manifest":{"resources":[]}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u"}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":[]}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":{}}}"#) == nil)
        #expect(try read(#"{"transportUrl":{},"manifest":{"resources":[]}}"#) == nil)
        // A list where a name is expected, a null where a list is.
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[{"name":[]}]}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[{}]}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[["stream"]]}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[],"types":null}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[],"catalogs":null}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[],"name":[]}}"#) == nil)
        #expect(try read(#"{"transportUrl":"u","manifest":{"resources":[{"name":"stream","idPrefixes":"tt"}]}}"#) == nil)
        // An empty one is an addon that serves nothing.
        let empty = try #require(try read(#"{"transportUrl":"u/manifest.json","manifest":{"resources":[]}}"#))
        #expect(empty.base == "u")
        #expect(!empty.serves("stream", type: "movie", id: "tt1"))
    }

    @Test func aNullIsTheWordNullWhereKotlinReadsContent() throws {
        // `jsonPrimitive.content` of a JSON null is "null"; `contentOrNull` is nothing.
        let a = try #require(try read(#"{"transportUrl":null,"manifest":{"name":null,"resources":[null,{"name":null}]}}"#))
        #expect(a.base == "null")
        #expect(a.name == "Addon")
        #expect(a.serves("null", type: "x", id: "y"))
    }

    @Test func aBadCatalogIsLeftOutAndTheRestStays() throws {
        let a = try #require(try read("""
            {"transportUrl":"u","manifest":{"resources":[],"catalogs":[
              {"type":"a","id":"1","extra":null},
              {"type":"b","id":"2","extra":[3]},
              {"type":"c","id":"3","extra":[{"isRequired":[]}]},
              {"type":"d","id":"4","extraRequired":{}},
              {"type":"e","id":"5","extra":[{"name":"genre","options":[["x"]]}]},
              {"type":"f","id":"6","extra":[{"name":"genre","options":["A",null,"B",3]}],"name":"Six"},
              {"type":null,"id":6}
            ]}}
            """))
        #expect(a.catalogs.map(\.id) == ["6", "6"])
        #expect(a.catalogs[0].genres == ["A", "B", "3"])
        #expect(a.catalogs[0].name == "Six")
        // A null type and a number id read as their content.
        #expect(a.catalogs[1] == Catalog(type: "null", id: "6", name: "", genres: [], browsable: true))
    }

    @Test func catalogPathCarriesItsExtras() {
        #expect(Stremio.catalogPath("top") == "top")
        #expect(Stremio.catalogPath("top", genre: "Sci-Fi") == "top/genre=Sci-Fi")
        #expect(Stremio.catalogPath("top", skip: 50) == "top/skip=50")
        #expect(Stremio.catalogPath("top", genre: "Reality TV", skip: 50) == "top/genre=Reality%20TV&skip=50")
        // Nothing to skip, nothing said.
        #expect(Stremio.catalogPath("top", genre: "Drama", skip: 0) == "top/genre=Drama")
        #expect(Stremio.catalogPath("top", skip: -5) == "top")
        // Java's URLEncoder: a plus is %2B, an accent is its UTF-8, the star stays.
        #expect(Stremio.catalogPath("x", genre: "A+B & C/D") == "x/genre=A%2BB%20%26%20C%2FD")
        #expect(Stremio.catalogPath("x", genre: "Com\u{e9}die") == "x/genre=Com%C3%A9die")
        #expect(Stremio.catalogPath("x", genre: "a*b_c-d.e~f") == "x/genre=a*b_c-d.e%7Ef")
        #expect(Stremio.catalogPath("x", genre: "\u{1F600}") == "x/genre=%F0%9F%98%80")
        #expect(Stremio.catalogPath("x", genre: "") == "x/genre=")
    }

    @Test func metaIsAskedOfTheAddonsThenKitsuThenCinemeta() throws {
        let anime = try #require(try read(#"{"transportUrl":"https://k.example/manifest.json","manifest":{"resources":[{"name":"meta","idPrefixes":["kitsu:"]}]}}"#))
        let tmdb = try #require(try read(#"{"transportUrl":"https://t.example/manifest.json","manifest":{"resources":[{"name":"meta","idPrefixes":["tmdb:"]},"stream"]}}"#))
        let sources = try #require(try read(#"{"transportUrl":"https://s.example/manifest.json","manifest":{"resources":["stream"]}}"#))
        let all = [anime, tmdb, sources]
        #expect(Stremio.metaBases(all, type: "series", id: "tt1") == ["https://v3-cinemeta.strem.io"])
        #expect(Stremio.metaBases(all, type: "movie", id: "tmdb:movie:1") == ["https://t.example", "https://v3-cinemeta.strem.io"])
        #expect(Stremio.metaBases(all, type: "anime", id: "kitsu:1") == ["https://k.example", "https://anime-kitsu.strem.fun", "https://v3-cinemeta.strem.io"])
        #expect(Stremio.metaBases([], type: "anime", id: "kitsu:1") == ["https://anime-kitsu.strem.fun", "https://v3-cinemeta.strem.io"])
    }

    @Test func aLibraryIdNoAddonServesIsFoundByName() {
        #expect(Stremio.nameSearchPath(id: "tmdb:movie:1", name: "Am\u{e9}lie & Co") == "top/search=Am%C3%A9lie%20%26%20Co")
        #expect(Stremio.nameSearchPath(id: "tmdb:movie:1", name: "  ") == nil)
        #expect(Stremio.nameSearchPath(id: "tt1", name: "Heat") == nil)
    }

    @Test func someAddonsBringWhatATmdbKeyWould() {
        func addon(_ id: String, _ name: String) -> Addon { Addon(base: "https://a.example", name: name, resources: [], id: id) }
        #expect(addon("com.aio.metadata", "AIOMetadata").bringsTmdb && addon("com.stremio.streaming-catalogs", "Streaming Catalogs").bringsTmdb && addon("x", "The TMDB Addon").bringsTmdb)
        #expect(!addon("com.linvo.cinemeta", "Cinemeta").bringsTmdb && !addon("", "Sources").bringsTmdb)
    }

    /// What follows the "?" can be the addon's sign-in: it stays at the end of whatever it is asked.
    @Test func aSignInAfterTheManifestGoesWithEveryRequest() async throws {
        let a = try #require(try read(#"{"transportUrl":"https://a.test/cfg/manifest.json?token=x","manifest":{"id":"a","types":["movie"],"resources":["stream","meta","subtitles"]}}"#))
        #expect(a.base == "https://a.test/cfg?token=x")
        let http = StubHTTP { _ in HTTPResponse(200, "{}") }, client = AddonClient(http: http)
        func asked(_ work: () async -> Void) async -> Set<String> {
            let before = http.sent.count
            await work()
            return Set(http.sent.dropFirst(before).map(\.url))
        }
        let sources: Set = ["https://a.test/cfg/stream/movie/tt1.json?token=x"]
        #expect(await asked { for await _ in client.answers([a], SourceQuestion(type: "movie", ids: ["tt1"]), choices: StreamChoices()).answers {} } == sources)
        #expect(await asked { _ = await client.streams([a], type: "movie", id: "tt1") } == sources)
        #expect(await asked { _ = await client.addonStreams([a], type: "movie", id: "tt1") } == sources)
        #expect(await asked { _ = await client.subtitles([a], type: "movie", id: "tt1") } == ["https://a.test/cfg/subtitles/movie/tt1.json?token=x"])
        #expect(await asked { _ = try? await client.meta([a], type: "movie", id: "tt1", name: "", strict: true) } == ["https://a.test/cfg/meta/movie/tt1.json?token=x"])
        #expect(await asked { _ = try? await client.catalog(a.base, type: "movie", id: "top") } == ["https://a.test/cfg/catalog/movie/top.json?token=x"])
        #expect(await asked { _ = await ServiceHealth.read([Addon(base: a.base, name: "AIOStatus", resources: [])], http: http) } == [
            "https://a.test/cfg/catalog/other/debridstatus_catalog.json?token=x",
            "https://a.test/cfg/stream/movie/tt0111161.json?token=x", "https://a.test/cfg/stream/series/tt0944947.json?token=x",
        ])
    }

    /// The places given to the sources of a title's words are saved under the digest of the addon's address, which the web app makes the same way.
    @Test func anAddonKeepsTheNameItIsSavedUnder() throws {
        func sha(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
        let plain = try #require(try read(#"{"transportUrl":"https://a.test/cfg/manifest.json","manifest":{"resources":["meta"]}}"#))
        #expect(plain.base == "https://a.test/cfg" && MetaSources.key(plain) == sha("https://a.test/cfg") && plain.origin == PlayedSource.digest("https://a.test/cfg"))
        let signed = try #require(try read(#"{"transportUrl":"https://a.test/cfg/manifest.json?token=x","manifest":{"resources":["meta"]}}"#))
        #expect(MetaSources.key(signed) == sha("https://a.test/cfg/manifest.json?token=x"))
        // Its own lists' titles are known to be its own.
        #expect(signed.origin == Addon.origin(addonBase("https://a.test/cfg/manifest.json?token=x")))
    }
}
