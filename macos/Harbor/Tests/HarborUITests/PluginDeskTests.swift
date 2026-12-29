import Foundation
@testable import HarborKit
@testable import HarborUI
import Testing

/// Repositories, installing and asking, against a server on this Mac that stands for every site.
@MainActor @Suite(.serialized)
final class PluginDeskTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "desk-\(UUID().uuidString)", directoryHint: .isDirectory)
    let secrets = MemoryStore()
    let site: PluginSandboxTests.Door
    let pages = Locked<[String: String]>([:])
    var desk: PluginDesk

    static let entries = #"[{"id":"a","name":"A","entry":"a.js","version":"1"},{"id":"bad","name":"Bad","entry":"bad.js"},{"id":"late","name":"Late","entry":"late.js","timeoutMs":600},{"id":"x","name":"X","entry":"a.js","nsfw":true}]"#

    init() {
        let pages = pages
        site = PluginSandboxTests.Door { path in pages.withLock { $0[path] } }
        desk = PluginDesk(folder: folder, secrets: secrets, files: PluginSandboxTests.files, environment: ["HARBOR_DEV_PLUGINS": "\(site.port)"])
        pages.withLock {
            $0["/m/r/main/manifest.json"] = #"{"name":"Mine","type":"stream","plugins":"# + Self.entries + "}"
            $0["/m/r/main/a.js"] = "return { id: 'a', name: 'A', settings: () => [{ type: 'text', key: 'pass', label: 'P', isPassword: true }, { type: 'toggle', key: 'on' }], streams: async (q) => { const r = await harbor.http('https://films.example.org/list'); return [{ url: 'https://films.example.org/' + r.body + '/' + q.settings.pass, quality: '1080p' }]; } };"
            $0["/m/r/main/bad.js"] = "return { id: 'bad', name: 'B', streams: async () => { throw new Error('gone'); } };"
            $0["/m/r/main/late.js"] = "return { id: 'late', name: 'L', streams: () => { for (;;) {} } };"
            $0["/list"] = "one"
            $0["/plain/manifest.json"] = #"{"plugins":[{"id":"n","name":"N","entry":"n.js"}]}"#
            $0["/plain/n.js"] = "return { id: 'n', name: 'N', search: () => [] };"
        }
    }

    deinit { site.shut(); try? FileManager.default.removeItem(at: folder) }

    private func again() -> PluginDesk { PluginDesk(folder: folder, secrets: secrets, files: PluginSandboxTests.files, environment: ["HARBOR_DEV_PLUGINS": "\(site.port)"]) }

    @Test func fromALinkToSources() async throws {
        let repo = try await desk.add("https://github.com/m/r")
        #expect(repo.url == "https://raw.githubusercontent.com/m/r/main/manifest.json" && repo.entries.count == 4 && desk.plugins.isEmpty)
        await #expect(throws: PluginError(.alreadyAdded)) { try await desk.add("https://github.com/m/r") }
        await #expect(throws: PluginError(.notARepo)) { try await desk.add("https://sites.example.org/plain") }
        for e in repo.entries { try await desk.install(repo, e) }

        let a = try #require(desk.installed(repo, repo.entries[0]))
        let fields = try await desk.fields(a)
        #expect(fields.map(\.key) == ["pass", "on"])
        desk.keep(a.id, JSON.Object([("pass", "secret"), ("on", true)]), fields)
        #expect(secrets.keys.count == 1)
        #expect(try !String(contentsOf: folder.appending(path: "plugins.json"), encoding: .utf8).contains("secret\""))
        #expect(desk.values(desk.plugin(a.id)!) == JSON.Object([("pass", "secret"), ("on", true)]))

        let single = Addon.plugins(desk.plugins.filter { $0.runs(adult: false) }, byRepo: false), whole = Addon.plugins(desk.plugins, byRepo: true)
        #expect(single.map(\.name) == ["A", "Bad", "Late"] && whole.map(\.name) == ["Mine"])
        #expect(single[0].serves("stream", type: "movie", id: "tt1") && !single[0].serves("stream", type: "movie", id: "kitsu:1"))
        let request = PluginRequest(movie: true, ids: ["tt1"], title: "Film", year: 2001, season: nil, episode: nil)
        let answer = try await desk.answer(single[0], request, wait: 8, adult: false)
        #expect(answer["streams"]?.array?.count == 1)
        #expect(answer["streams"]?.array?.first?["url"] == "https://films.example.org/one/secret")
        #expect(desk.health[a.id]?.count == 1 && desk.health[a.id]?.hosts == ["films.example.org"])
        // Behind the repository's one name: the adult one stays out, and those that fail take nothing from the rest.
        #expect(try await desk.answer(whole[0], request, wait: 8, adult: false)["streams"]?.array?.count == 1)
        #expect(try await desk.answer(whole[0], request, wait: 8, adult: true)["streams"]?.array?.count == 2)

        // Bad and Late failed twice; the third time stands them down.
        _ = try await desk.answer(whole[0], request, wait: 8, adult: false)
        #expect(desk.plugins.filter(\.paused).map(\.entry.name) == ["Bad", "Late"])
        pages.withLock { $0["/m/r/main/bad.js"] = "return { id: 'bad', name: 'B', streams: async () => [] };" }
        try await desk.install(repo, repo.entries[1])
        #expect(desk.plugin(PluginRepo.pluginId(repo.url, "bad"))?.paused == false)

        let later = again()
        #expect(later.plugins == desk.plugins && later.repos == desk.repos)
        desk.remove(repo)
        #expect(desk.plugins.isEmpty && desk.repos.isEmpty && secrets.keys.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["plugins.json"])
        #expect(desk.box?.isOpen == false)
    }

    @Test func newVersionsAreOfferedAndCanBeTakenBack() async throws {
        let repo = try await desk.add("https://github.com/m/r")
        try await desk.install(repo, repo.entries[0])
        let id = desk.plugins[0].id, old = pages.withLock { $0["/m/r/main/a.js"]! }
        pages.withLock {
            $0["/m/r/main/manifest.json"] = #"{"name":"Mine","type":"stream","plugins":[{"id":"a","name":"A","entry":"a.js","version":"2"}]}"#
            $0["/m/r/main/a.js"] = old + "\n// two"
        }
        await desk.refresh(repo.url)
        #expect(desk.plugin(id)?.updateVersion == "2" && desk.plugin(id)?.entry.version == "1")
        try await desk.update(desk.plugin(id)!)
        #expect(desk.plugin(id)?.updateVersion == nil && desk.plugin(id)?.entry.version == "2" && desk.plugin(id)?.previous?.version == "1")
        desk.revert(desk.plugin(id)!)
        #expect(desk.plugin(id)?.entry.version == "1" && desk.plugin(id)?.updateVersion == "2" && desk.plugin(id)?.hash == PluginShelf.hash(old))
        pages.withLock { $0["/m/r/main/manifest.json"] = nil }
        await desk.refresh(repo.url)
        #expect(desk.repos[0].failed && desk.plugins.count == 1)
        pages.withLock { $0["/m/r/main/manifest.json"] = #"{"name":"Mine","type":"stream","plugins":[]}"# }
        await desk.refresh(repo.url)
        #expect(desk.plugins[0].listed == false && !desk.plugins[0].runs(adult: true))
    }

    @Test func changedFilesDoNotRun() async throws {
        let repo = try await desk.add("https://github.com/m/r")
        try await desk.install(repo, repo.entries[0])
        let p = desk.plugins[0]
        try "return { id: 'a', name: 'A', streams: () => [] }".write(to: folder.appending(path: "\(p.hash).js"), atomically: true, encoding: .utf8)
        #expect(await desk.check(p.id, wait: 8)?.error != nil)
        #expect(desk.plugins[0].filesChanged && again().plugins[0].filesChanged)
    }
}
