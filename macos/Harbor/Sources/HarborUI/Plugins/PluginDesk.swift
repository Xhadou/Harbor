import HarborKit
import SwiftUI

/// The plugins of this Mac: what is installed, from where, how each is doing, and asking them for
/// sources (runtime.ts, install.ts, repos.ts). The code itself runs in `PluginSandbox`.
@MainActor @Observable
final class PluginDesk {
    static let shared = PluginDesk(folder: AppPaths.support.appending(path: "Plugins", directoryHint: .isDirectory), secrets: KeychainStore(service: AppPaths.bundleId),
                                   files: PluginFiles(folder: Bundle.main.resourceURL?.appending(path: "Plugins")), environment: HarborEnvironment.current)

    struct Health: Equatable {
        var ms = 0
        var count: Int?
        var error: String?, skip: String?, title: String?
        var skipped: Date?
        var hosts: [String] = []
    }
    struct Line: Hashable {
        var at = Date()
        var level: String, text: String
    }
    struct Check: Equatable {
        var count = 0, ms = 0, requests = 0
        var error: String?
    }

    private(set) var repos: [PluginRepo] = []
    private(set) var plugins: [InstalledPlugin] = []
    private(set) var health: [String: Health] = [:]
    private(set) var logs: [String: [Line]] = [:]

    @ObservationIgnored private let shelf: PluginShelf
    @ObservationIgnored private let secrets: Store
    @ObservationIgnored let box: PluginSandbox?
    @ObservationIgnored private var workers: [String: PluginWorker] = [:]
    @ObservationIgnored private var sweeping: Task<Void, Never>?
    @ObservationIgnored private let gate = PluginLanes(8)
    @ObservationIgnored private var icons: [String: SystemPicture] = [:]
    @ObservationIgnored private var daily: Task<Void, Never>?

    init(folder: URL, secrets: Store, files: PluginFiles?, environment: [String: String] = [:]) {
        let shelf = PluginShelf(folder: folder), kept = shelf.read(), box = files.map { PluginSandbox(files: $0) }
        if let files { box?.http = FencedHTTP(fence: files.fence, environment: environment) }
        self.shelf = shelf
        self.secrets = secrets
        self.box = box
        repos = kept.repos
        plugins = kept.plugins
    }

    func plugin(_ id: String) -> InstalledPlugin? { plugins.first { $0.id == id } }
    /// By the name its sources go under.
    func isAdult(_ name: String) -> Bool { plugins.contains { $0.entry.nsfw && ($0.entry.name == name || $0.repoName == name) } }
    func installed(_ repo: PluginRepo, _ entry: PluginEntry) -> InstalledPlugin? { plugin(PluginRepo.pluginId(repo.url, entry.id)) }

    private func save() { try? shelf.write(repos, plugins) }

    private func put(_ p: InstalledPlugin) {
        if let i = plugins.firstIndex(where: { $0.id == p.id }) { plugins[i] = p } else { plugins.append(p) }
        save()
    }

    // MARK: Repositories

    private func reach() throws -> (box: PluginSandbox, http: FencedHTTP) {
        guard let box else { throw PluginError(.startFailed) }
        return (box, box.http)
    }

    func add(_ link: String) async throws -> PluginRepo {
        let (box, http) = try reach()
        let repo = try await http.add(link, known: repos)
        // One that doesn't say what it is for is asked by its first plugin, which reaches nothing meanwhile.
        if let first = http.firstToAsk(repo) {
            guard let first, let code = try? await http.code(first), await methods(box.worker(source(code, first), rules: .init(network: false))).contains("streams") else { throw PluginError(.notARepo) }
        }
        if repos.contains(where: { $0.url == repo.url }) { throw PluginError(.alreadyAdded) }
        repos.append(repo)
        sync(repo)
        return repo
    }

    private func methods(_ w: PluginWorker) async -> [String] {
        defer { w.dispose() }
        return (try? await w.methods(within: .seconds(8))) ?? []
    }

    func refresh(_ url: String) async {
        guard let i = repos.firstIndex(where: { $0.url == url }) else { return }
        var next = repos[i]
        do { next = try await reach().http.repo(url) } catch is CancellationError { return } catch { next.failed = true; next.checkedAt = Date() }
        guard let now = repos.firstIndex(where: { $0.url == url }) else { return }
        repos[now] = next
        next.failed ? save() : sync(next)
    }

    /// What the repository says of the plugins that came from it.
    private func sync(_ repo: PluginRepo) {
        for i in plugins.indices where plugins[i].repoUrl == repo.url {
            let entry = repo.entries.first { PluginRepo.pluginId(repo.url, $0.id) == plugins[i].id }
            plugins[i].repoName = repo.name
            plugins[i].listed = entry != nil
            if let entry { plugins[i].repoDisabled = !entry.enabled }
            plugins[i].updateVersion = entry.flatMap { $0.version == plugins[i].entry.version ? nil : $0.version }
        }
        save()
    }

    func remove(_ repo: PluginRepo) {
        for p in plugins where p.repoUrl == repo.url { uninstall(p.id) }
        repos.removeAll { $0.url == repo.url }
        save()
    }

    // MARK: Plugins

    private func source(_ code: String, _ e: PluginEntry, _ settings: JSON.Object = JSON.Object()) -> String {
        box?.files.source(code, script: e.script, id: e.id, name: e.name, settings: settings) ?? ""
    }

    /// Fetched, compared with the manifest's checksum, and started once: only what works is kept.
    func install(_ repo: PluginRepo, _ entry: PluginEntry) async throws {
        let (box, http) = try reach()
        let code = try await http.code(entry), before = installed(repo, entry)
        let w = box.worker(source(code, entry, before.map(values) ?? JSON.Object()), rules: .init())
        defer { w.dispose() }
        let methods: [String]
        do { methods = try await w.methods() } catch let e as PluginWorker.Fault {
            throw e.description.contains("not-stream-plugin") ? PluginError(.notStreamPlugin) : PluginError(.startFailed, Self.short(e.description))
        }
        guard methods.contains("streams") else { throw PluginError(.notStreamPlugin) }
        guard repos.contains(where: { $0.url == repo.url }) else { return }
        let hash = try shelf.keep(code)
        stop(PluginRepo.pluginId(repo.url, entry.id))
        put(InstalledPlugin(repo: repo, entry: entry, hash: hash, before: installed(repo, entry)))
    }

    /// An error's own words, without the lines of where in the code it was.
    static func short(_ s: String) -> String { String((s.split(separator: "\n").first ?? "").prefix(300)) }

    func update(_ p: InstalledPlugin) async throws {
        guard let repo = repos.first(where: { $0.url == p.repoUrl }), let entry = repo.entries.first(where: { $0.id == p.entry.id }) else { throw PluginError(.noAnswer) }
        try await install(repo, entry)
    }

    /// Back to the version before; its code is still here.
    func revert(_ p: InstalledPlugin) {
        guard var next = plugin(p.id), let was = next.previous else { return }
        next.updateVersion = next.entry.version
        next.entry.version = was.version
        next.hash = was.hash
        next.previous = nil
        next.failures = 0
        next.filesChanged = shelf.source(was.hash) == nil
        stop(p.id)
        put(next)
    }

    func uninstall(_ id: String) {
        guard let p = plugin(id) else { return }
        stop(id)
        for k in p.secretKeys { secrets.remove(secret(id, k)) }
        plugins.removeAll { $0.id == id }
        health[id] = nil
        logs[id] = nil
        icons[id] = nil
        save()
    }

    func enable(_ id: String, _ on: Bool) {
        guard var p = plugin(id) else { return }
        if !on { stop(id) }
        p.enabled = on
        p.failures = 0
        put(p)
    }

    // MARK: Settings

    private func secret(_ id: String, _ key: String) -> String { "harbor.plugin.secret.v1.\(id).\(key)" }

    func values(_ p: InstalledPlugin) -> JSON.Object {
        var out = p.values
        for k in p.secretKeys { if let v = secrets.string(secret(p.id, k)) { out[k] = .string(v) } }
        return out
    }

    /// The form it asks for. It gets no network while it is read.
    func fields(_ p: InstalledPlugin) async throws -> [PluginField] {
        guard let code = shelf.source(p.hash) else { throw PluginError(.startFailed) }
        let w = try reach().box.worker(source(code, p.entry, values(p)), rules: .init(network: false), heard: ear(p.id))
        defer { w.dispose() }
        guard try await w.methods().contains("settings") else { return [] }
        return PluginField.read(try await w.call("settings", [], within: .seconds(10)))
    }

    func keep(_ id: String, _ values: JSON.Object, _ fields: [PluginField]) {
        guard var p = plugin(id) else { return }
        let hidden = Set(fields.compactMap { f in if case .text(_, true, _) = f.kind { f.key } else { nil } })
        var plain = JSON.Object(), keys: [String] = []
        for (k, v) in values {
            guard hidden.contains(k) else { plain[k] = v; continue }
            if let text = v.string, !text.isEmpty { secrets.set(text, for: secret(id, k)); keys.append(k) } else { secrets.remove(secret(id, k)) }
        }
        p.secretKeys = keys + p.secretKeys.filter { !keys.contains($0) && values[$0] == nil }
        p.values = plain
        stop(id)
        put(p)
    }

    // MARK: At work

    private func ear(_ id: String) -> (PluginWorker.Heard) -> Void {
        { [weak self] h in
            switch h {
            case .log(let level, let text): self?.note(id, level, text)
            case .asked(let url):
                guard let self, let host = URL(string: url)?.host()?.lowercased(), health[id]?.hosts.contains(host) != true else { return }
                health[id, default: Health()].hosts = (health[id]?.hosts ?? []).suffix(39) + [host]
            }
        }
    }

    private func note(_ id: String, _ level: String, _ text: String) {
        logs[id] = (logs[id] ?? []).suffix(199) + [Line(level: level, text: String(text.prefix(600)))]
    }

    private func stop(_ id: String) { workers.removeValue(forKey: id)?.dispose() }

    private func worker(_ p: InstalledPlugin) throws -> PluginWorker {
        if let w = workers[p.id], !w.isOver { return w }
        guard let code = shelf.source(p.hash) else {
            if let i = plugins.firstIndex(where: { $0.id == p.id }) { plugins[i].filesChanged = true }
            throw PluginError(.startFailed)
        }
        let w = try reach().box.worker(source(code, p.entry, values(p)), rules: .init(openHeaders: true), heard: ear(p.id))
        workers[p.id] = w
        sweep()
        return w
    }

    /// One that has had nothing to do for five minutes goes, and all but the last four.
    private func sweep() {
        guard sweeping == nil else { return }
        sweeping = Task {
            while !workers.isEmpty {
                try? await Task.sleep(for: .seconds(60))
                let idle = workers.filter { $0.value.idle }.sorted { $0.value.used < $1.value.used }
                for (i, e) in idle.enumerated() where e.value.isOver || e.value.used.duration(to: .now) > .seconds(300) || i < idle.count - 4 { stop(e.key) }
            }
            sweeping = nil
        }
    }

    /// Three failures in a row stand it down; an answer brings it back.
    private func run(_ p: InstalledPlugin, _ request: PluginRequest, within limit: Duration) async throws -> (value: JSON, ms: Int, requests: Int) {
        await gate.enter()
        defer { gate.leave() }
        try Task.checkCancellation()
        let start = ContinuousClock.now
        func ms() -> Int { let d = start.duration(to: .now).components; return Int(d.seconds) * 1000 + Int(d.attoseconds / 1_000_000_000_000_000) }
        do {
            let w = try worker(p), before = w.requests
            let value = try await w.call("streams", [request.json(values(p))], within: limit), count = value.array?.count ?? value["streams"]?.array?.count ?? 0, took = ms(), asked = w.requests - before
            var h = health[p.id] ?? Health()
            (h.ms, h.count, h.error, h.skip, h.title) = (took, count, nil, nil, request.title)
            health[p.id] = h
            note(p.id, "info", "\(count) streams for \(request.title) in \(String(format: "%.1f", Double(took) / 1000))s, \(asked) requests")
            if var now = plugin(p.id), now.failures > 0 { now.failures = 0; put(now) }
            return (value, took, asked)
        } catch let e {
            if e is CancellationError || Task.isCancelled { throw CancellationError() }
            let text = Self.short(String(describing: e))
            var h = health[p.id] ?? Health()
            (h.ms, h.count, h.error, h.title) = (ms(), nil, text, request.title)
            health[p.id] = h
            note(p.id, "error", text)
            if var now = plugin(p.id) { now.failures += 1; put(now); if now.paused { stop(p.id) } }
            throw e
        }
    }

    func check(_ id: String, wait: Double) async -> Check? {
        guard let p = plugin(id) else { return nil }
        let start = ContinuousClock.now
        do {
            let r = try await run(p, .sample, within: Self.limit(p, wait))
            return Check(count: r.value.array?.count ?? r.value["streams"]?.array?.count ?? 0, ms: r.ms, requests: r.requests)
        } catch is CancellationError { return nil } catch { return Check(ms: Int(start.duration(to: .now).components.seconds) * 1000, error: Self.short(String(describing: error))) }
    }

    private static func limit(_ p: InstalledPlugin, _ wait: Double) -> Duration { .milliseconds(Int(min(p.entry.timeoutMs ?? .infinity, wait * 1000))) }

    private func ask(_ p: InstalledPlugin, _ request: PluginRequest, _ wait: Double) async -> JSON {
        if p.entry.script, request.tmdb == nil {
            let why = "No TMDB id for \(request.title.isEmpty ? request.id : request.title)"
            health[p.id, default: Health()].skip = why
            health[p.id]?.skipped = .now
            note(p.id, "warn", why)
            return .null
        }
        return (try? await run(p, request, within: Self.limit(p, wait)).value) ?? .null
    }

    /// What the plugins behind one addon of the search have. One that fails gives none.
    func answer(_ addon: Addon, _ request: PluginRequest, wait: Double, adult: Bool) async throws -> JSON {
        guard let box else { return ["streams": []] }
        let read = PluginStreams(fence: box.files.fence), asked = Addon.plugins(at: addon.base, among: plugins).filter { $0.runs(adult: adult) }
        let found = await withTaskGroup(of: (Int, [JSON]).self) { group in
            for (i, p) in asked.enumerated() {
                group.addTask { (i, read.read(await self.ask(p, request, wait), for: request, plugin: p.entry.name)) }
            }
            var all = [[JSON]](repeating: [], count: asked.count)
            for await (i, s) in group { all[i] = s }
            return all.flatMap { $0 }
        }
        try Task.checkCancellation()
        return ["streams": .array(found)]
    }

    // MARK: Pictures and the daily look

    func icon(_ url: String) async -> SystemPicture? {
        if let have = icons[url] { return have }
        guard let data = await box?.http.icon(url), let image = SystemPicture(data: data) else { return nil }
        icons[url] = image
        return image
    }

    /// auto-check.ts: once a day, a minute after sources were first looked for. It only looks.
    func checkDaily(_ model: AppModel) {
        guard daily == nil, !repos.isEmpty, model.flag("pluginsAutoCheck") else { return }
        let key = "harbor.plugins.lastCheck.v1", store = model.store
        guard nowMs() - (store.string(key).flatMap(Int.init) ?? 0) >= 86_400_000 else { return }
        daily = Task {
            try? await Task.sleep(for: .seconds(60))
            store.set("\(nowMs())", for: key)
            for r in repos { await refresh(r.url) }
            daily = nil
        }
    }
}

extension AppModel {
    /// Plugins marked as adult only where the profile shows such things, and never to a child.
    var adultPlugins: Bool { active?.kid != true && setting("hideContent")?["adult"] == false }

    var pluginWait: Double { StreamChoices(settings: settings).addonTimeout }

    var pluginAddons: [Addon] {
        guard flag("pluginsEnabled") else { return [] }
        let adult = adultPlugins
        return Addon.plugins(PluginDesk.shared.plugins.filter { $0.runs(adult: adult) }, byRepo: flag("pluginsGroupByRepo"))
    }

    /// Asks a plugin on behalf of the search for `r`'s sources.
    func pluginAnswers(_ r: SourcesRequest) -> @Sendable (Addon) async throws -> JSON {
        let asked = asked(r), adult = adultPlugins, wait = pluginWait, key = browse?.tmdbKey, tmdb = browse?.tmdb, client = client
        let ids = [r.videoId, r.title.id].reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let request = PluginRequest(movie: r.title.isMovie, ids: ids, title: asked.name, year: asked.year, season: asked.season, episode: asked.episode)
        let whole = Task { () -> PluginRequest in
            var q = request
            if let tmdb { await q.findTmdb(tmdb, key: key, client: client) }
            return q
        }
        PluginDesk.shared.checkDaily(self)
        return { addon in try await PluginDesk.shared.answer(addon, await whole.value, wait: wait, adult: adult) }
    }
}
