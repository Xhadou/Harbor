import Foundation
import Testing
@testable import HarborKit

/// Kinds, advice and order against what the addon store's TypeScript says of the same addons
/// (scripts/native-addon-goldens.mjs).
struct AddonStoreTests {
    let golden: JSON
    let addons: [JSON.Object]

    init() throws {
        golden = try Golden.load("addon-store")
        addons = golden["addons"]!.array!.map { $0.object! }
    }

    private func ids(_ list: [JSON.Object]) -> [String] { list.compactMap(AddonManager.idOf) }
    private func list(_ key: String) -> [[String]] { golden[key]!.array!.map { $0.array!.map { $0.string! } } }

    @Test func kinds() {
        #expect(addons.map { AddonKind($0).rawValue } == golden["kinds"]!.array!.map { $0.string! })
        #expect(addons.map(AddonManager.isAdult) == golden["adult"]!.array!.map { $0.bool! })
        #expect(Set(addons.map(AddonKind.init)) == Set(AddonKind.allCases))
    }

    @Test func advice() {
        #expect(addons.map { ids(AddonAdvice.related($0, addons)) } == list("related"))
        let installed = Set(golden["installed"]!.array!.map { $0.string! })
        #expect(addons.map { ids(AddonAdvice.recommended($0, addons, installed: installed, except: ["org.example.3"])) } == list("recommended"))
    }

    @Test func order() {
        let small = Array(addons.prefix(6))
        for o in golden["orders"]!.array! {
            let gives = AddonOrder.apply(small, o["order"]!.array!.map { $0.string! }).compactMap(AddonManager.urlOf)
            #expect(gives == o["gives"]!.array!.map { $0.string! })
        }
        for m in golden["moves"]!.array! {
            #expect(AddonOrder.move([0, 1, 2, 3, 4, 5], from: m["from"]!.int!, to: m["to"]!.int!) == m["gives"]!.array!.map { $0.int! })
        }
        var other = small
        other[0]["manifest"] = .object(other[0].object("manifest")!.setting([("version", "2")]))
        let lists = ["same": small.reversed(), "short": Array(small.dropFirst()), "twice": small.dropFirst() + [small[1]], "other": other]
        for (k, l) in lists { #expect(AddonOrder.sameItems(small, l) == golden["valid"]![k]!.bool!, "\(k)") }
    }
}

/// Writing an order: checked against the shelf first, read back after, the old one kept.
struct AddonOrderTests {
    /// A shelf in memory; `after` changes what a write leaves behind.
    private actor Shelf: AddonShelf {
        nonisolated let id = "test", stremio = true
        var items: [JSON.Object]
        var fails = (read: false, write: false)
        var after: (@Sendable ([JSON.Object]) -> [JSON.Object])?
        var writes = 0

        init(_ items: [JSON.Object]) { self.items = items }
        func set(read: Bool = false, write: Bool = false, after: (@Sendable ([JSON.Object]) -> [JSON.Object])? = nil) { fails = (read, write); self.after = after }
        func read() throws -> [JSON.Object] { if fails.read { throw Unreachable() }; return items }
        func write(before: [JSON.Object], next: [JSON.Object]) throws {
            if fails.write { throw Unreachable() }
            writes += 1
            items = after?(next) ?? next
        }
    }

    private func addon(_ id: String, _ url: String? = nil) -> JSON.Object {
        ["transportUrl": .string(url ?? "https://\(id).example/manifest.json"), "manifest": ["id": .string(id), "name": .string(id.uppercased())], "extra": 1]
    }

    private func result(_ shelf: Shelf, _ a: [JSON.Object], _ b: [JSON.Object], _ secrets: Store = MemoryStore()) async -> AddonOrder.Failure? {
        do { try await AddonOrder.save(shelf, baseline: a, next: b) { AddonOrder.backUp(a, secrets, "p", now: Date(timeIntervalSince1970: 5)) }; return nil } catch { return error }
    }

    @Test func savesOnlyWhatItFound() async {
        let list = [addon("a"), addon("b"), addon("c")], next = [list[2], list[0], list[1]], secrets = MemoryStore()
        let shelf = Shelf(list)
        #expect(await result(shelf, list, next, secrets) == nil)
        #expect(await shelf.items == next)
        #expect(AddonOrder.backups(secrets, "p").map(\.names) == [["A", "B", "C"]])
        // Another device changed it meanwhile.
        #expect(await result(shelf, list + [addon("d")], [addon("d")] + list) == .changed)
        #expect(await result(shelf, list, Array(list.dropLast())) == .notTheSame)
        #expect(await result(shelf, [], []) == .notTheSame)
        #expect(await shelf.writes == 1)
        await shelf.set(read: true)
        #expect(await result(shelf, next, list) == .unreachable)
        await shelf.set(write: true)
        #expect(await result(shelf, next, list) == .notWritten)
        await shelf.set { $0.reversed() }
        #expect(await result(shelf, next, list) == .otherOrder)
    }

    @Test func keepsFiveBackupsPerProfile() {
        let secrets = MemoryStore()
        for i in 0..<7 { AddonOrder.backUp([addon("a\(i)")], secrets, "p", now: Date(timeIntervalSince1970: Double(i))) }
        AddonOrder.backUp([], secrets, "p", now: Date(timeIntervalSince1970: 99))
        #expect(AddonOrder.backups(secrets, "p").map(\.names) == [["A6"], ["A5"], ["A4"], ["A3"], ["A2"]])
        #expect(AddonOrder.backups(secrets, "p").first?.at == Date(timeIntervalSince1970: 6))
        #expect(AddonOrder.backups(secrets, "other").isEmpty)
    }

    @Test func switchesStayWithTheProfile() {
        let secrets = MemoryStore()
        AddonSwitches.set("https://a/manifest.json", on: false, secrets, "p")
        AddonSwitches.set("https://b/manifest.json", on: false, secrets, "p")
        AddonSwitches.set("https://a/manifest.json", on: true, secrets, "p")
        #expect(AddonSwitches.off(secrets, "p") == ["https://b/manifest.json"])
        #expect(AddonSwitches.off(secrets, "q").isEmpty)
        AddonSwitches.set("https://b/manifest.json", on: true, secrets, "p")
        #expect(secrets.keys.isEmpty)
    }

    @Test func aLinkAddsUpdatesOrReplaces() {
        let list = [addon("a", "https://a.example/one/manifest.json"), addon("b", "https://b.example/manifest.json")]
        let new = addon("c"), again = addon("a", "https://a.example/two/manifest.json"), other = addon("z", "https://b.example/manifest.json?x=1")
        #expect(AddonInstall.match(new, in: list) == .new)
        #expect(AddonInstall.match(list[0], in: list) == .there)
        #expect(AddonInstall.match(again, in: list) == .update("https://a.example/one/manifest.json"))
        #expect(AddonInstall.match(other, in: list) == .replace("https://b.example/manifest.json", name: "B"))
        #expect(AddonInstall.match(new, in: list, managed: "https://b.example/manifest.json") == .replace("https://b.example/manifest.json", name: "B"))
        // Two copies already: a third joins them, and neither is lost.
        let two = list + [addon("a", "https://a.example/three/manifest.json")]
        #expect(AddonInstall.match(again, in: two) == .new)
        #expect(AddonInstall.apply(again, .update("https://a.example/one/manifest.json"), to: list) == [again, list[1]])
        #expect(AddonInstall.apply(new, .new, to: list) == list + [new])
        #expect(AddonInstall.apply(list[0], .there, to: list) == nil)
    }
}

/// The community's directory: read once an hour, shown from what is kept, Stremio's list when it is away.
struct AddonDirectoryTests {
    private static func entry(_ i: Int, _ more: String = "") -> String {
        #"{"uuid":"u\#(i)","slug":"addon-\#(i)","stars":\#(100 - i),"manifestUrl":"https://d\#(i).example/manifest.json","createdAt":"2026-12-20T10:00:00.000Z","categories":[{"name":"anime","slug":"anime"}],"manifest":{"id":"d.\#(i)","name":"Addon \#(i)","version":"1","resources":["stream"],"types":["movie"]}\#(more)}"#
    }

    private static let stremio = #"{"addons":[{"transportUrl":"https://s.example/manifest.json","transportName":"http","manifest":{"id":"s.1","name":"Stremio one","description":"x"}},{"transportUrl":"https://d1.example/manifest.json","transportName":"http","manifest":{"id":"d.1","name":"Addon 1"}}]}"#

    private func http(down: Bool = false, more: Bool = false) -> StubHTTP {
        StubHTTP { r in
            if r.url.contains("addon_catalog") { return HTTPResponse(200, r.url.contains("community") ? Self.stremio : #"{"addons":[]}"#) }
            if down { throw Unreachable() }
            if r.url.contains("/categories") { return HTTPResponse(200, #"{"categories":[{"name":"Live TV","slug":"live+tv"}]}"#) }
            if r.url.contains("/addons/addon-1") { return HTTPResponse(200, Self.entry(1, #","documentation":" Read me. ""#)) }
            return HTTPResponse(200, #"{"addons":[\#(Self.entry(1)),\#(Self.entry(2)),{"slug":"broken"},\#(Self.entry(3).replacing("Addon 3", with: "Hentai 3"))],"pagination":{"hasNextPage":\#(more)}}"#)
        }
    }

    @Test func listsAPageAndStremiosOwnAfterTheLast() async {
        let last = await AddonDirectory(http: http(), store: nil).list(.top)
        #expect(last.addons.map(\.name) == ["Addon 1", "Addon 2", "Stremio one"] && !last.more)
        let first = await AddonDirectory(http: http(more: true), store: nil).list(.top, adult: true)
        #expect(first.addons.map(\.name) == ["Addon 1", "Addon 2", "Hentai 3"] && first.more)
        let a = first.addons[0]
        #expect(a.stars == 99 && a.slug == "addon-1" && a.categories.map(\.slug) == ["anime"] && a.manifestId == "d.1")
        #expect(a.isNew(now: Date(timeIntervalSince1970: 1_797_800_000)) && !a.isNew(now: Date(timeIntervalSince1970: 1_800_000_000)))
    }

    @Test func asksAsTheReleasedAppDoes() async {
        let h = http(), d = AddonDirectory(http: h, store: nil)
        _ = await d.list(.new, page: 2, limit: 20, search: "a b", category: "live+tv")
        #expect(h.sent.first?.url == "https://stremio-addons.net/api/v0/addons?page=2&limit=20&search=a%20b&nsfw=exclude&sort_by=createdAt&order=desc&category=live+tv")
        #expect(await d.categories().map(\.name) == ["Live TV"])
        #expect(await d.detail("addon-1")?.documentation == "Read me.")
    }

    @Test func standsInWithStremiosList() async {
        let d = AddonDirectory(http: http(down: true), store: nil)
        #expect(await d.list(.top).addons.map(\.name) == ["Stremio one", "Addon 1"])
        #expect(await d.list(.top, search: "STREMIO").addons.map(\.name) == ["Stremio one"])
        #expect(await d.categories() == AddonDirectory.known)
        #expect(await d.rising().isEmpty)
    }

    @Test func keepsAnswersForTheNextStart() async {
        let store = MemoryStore(), h = http(more: true)
        _ = await AddonDirectory(http: h, store: store).list(.top)
        let away = AddonDirectory(http: http(down: true), store: store)
        #expect(await away.list(.top).addons.count == 2)
        #expect(h.sent.count == 1)
        // A week later what is kept no longer counts.
        let later = AddonDirectory(http: http(down: true), store: store, now: { Date().addingTimeInterval(8 * 86400) })
        #expect(await later.list(.top).addons.map(\.name) == ["Stremio one", "Addon 1"])
    }

    @Test func tellsWhoRose() async {
        let index = await AddonDirectory(http: http(), store: nil).index(), store = MemoryStore(), start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(index.count == 3)
        #expect(StarHistory.movers(index, store: store, now: start).isEmpty)
        var later = index
        let one = Self.entry(1).replacing(#""stars":99"#, with: #""stars":120"#)
        later["d.1"] = DirectoryAddon(try! JSON(parsing: one).object!)
        let up = StarHistory.movers(later, store: store, now: start.addingTimeInterval(2 * 86400))
        #expect(up.map(\.gained) == [21] && up.first?.days == 2 && up.first?.addon.name == "Addon 1")
    }
}

@Suite struct AddonWordsTests {
    @Test func addressesForPeople() {
        #expect(AddonManager.optionsPage("https://a.example/key=1/manifest.json") == "https://a.example/key=1/configure")
        #expect(AddonManager.optionsPage("https://a.example/manifest.json?x=1") == "https://a.example/configure")
        #expect(AddonManager.optionsPage("https://a.example/other.json") == nil)
        #expect(AddonManager.maskedUrl("https://a.example/secret/manifest.json") == "https://a.example/…/manifest.json")
        #expect(!AddonManager.maskedUrl("https://user:secret@a.example/x/manifest.json").contains("secret"))
        #expect(AddonManager.stremioLink("https://a.example/manifest.json") == "stremio://a.example/manifest.json")
    }

    @Test func documentation() {
        let text = """
        # Title #
        Two lines
        of one text.

        - one
          - inner
        2. two
        > said
        ```
        a = 1
        # not a heading
        ```
        ![x](https://a.example/p.png) ![y](http://plain.example/p.png)
        ***
        <b>bold</b><!-- gone -->
        """
        #expect(Documentation.blocks(text) == [
            .heading(1, "Title"), .text("Two lines of one text."), .item(0, "•", "one"), .item(1, "•", "inner"), .item(0, "2.", "two"), .quote("said"),
            .code("a = 1\n# not a heading"), .picture("https://a.example/p.png"), .line, .text("bold"),
        ])
    }
}
