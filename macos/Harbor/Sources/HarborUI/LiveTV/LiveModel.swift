import AppKit
import HarborKit
import Observation
import UniformTypeIdentifiers

/// Live TV as one profile has it: its playlists, the one shown, and what is made of it. Everything
/// that goes over all channels happens off the main thread; the page only draws what comes out.
@MainActor
@Observable
final class LiveModel {
    enum Phase: Equatable { case loading, ready, failed(LiveFailure) }
    typealias TopRow = (row: NetworkRow, channels: [(network: Network, channel: LiveChannel)])

    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored let profile: Profile
    @ObservationIgnored let library: LiveLibrary
    @ObservationIgnored let files: SealedFiles
    @ObservationIgnored let shelf: LiveShelf
    @ObservationIgnored let titles: LiveTitleDesk

    private(set) var sources: [PlaylistSource] = []
    /// The list has been read once: before that an empty one says nothing.
    private(set) var known = false
    /// The account's playlists are the primary profile's.
    private(set) var borrowed = false
    private(set) var activeId: String?
    /// What the page shows; the guide over the picture has its own.
    @ObservationIgnored private(set) lazy var page = LiveBrowse(self, saves: "viewMode", mode: shelf.choice("viewMode").flatMap(LiveBrowse.Mode.init) ?? .home)
    /// What was started last.
    @ObservationIgnored private var tuned: LiveChannel?
    @ObservationIgnored private(set) lazy var multi = MultiDesk(self)
    @ObservationIgnored private(set) lazy var films = PlaylistFilms(self)
    @ObservationIgnored weak var over: LiveBrowse?
    /// The player, while it shows a channel: what is played goes to it.
    @ObservationIgnored weak var seat: LiveSeat?

    private(set) var phase = Phase.loading
    /// The kept playlist is shown while a newer one is fetched.
    private(set) var refreshing = false
    private(set) var playlist: LivePlaylist?
    private(set) var lineup: Lineup?
    private(set) var topRows: [TopRow] = []
    private(set) var home: LiveHome?
    private(set) var front = Front()

    private(set) var guide: GuideMatch?
    private(set) var guideLoading = false
    var guideError: String?
    /// Moves every half minute while a page of it is shown.
    private(set) var now = nowMs()

    private(set) var favorites: [KeptChannel]
    private(set) var favoriteIds: Set<String>
    private(set) var pins: [String]
    private(set) var prefs = GroupPrefs()
    private(set) var countries: [String] = []
    @ObservationIgnored private(set) var stats: [String: KeptChannel]

    /// Where the guide of each playlist was left: a time at its left edge, a row at its top.
    @ObservationIgnored var guidePlaces: [String: GuidePlace] = [:]
    struct GuidePlace { var time: Int; var row: Int }

    /// The form that is open.
    var form: PlaylistDraft?
    var removing: PlaylistSource?

    @ObservationIgnored private var base: Lineup.Base?
    /// The networks everybody knows, which the guide starts with.
    @ObservationIgnored private(set) var famous: [LiveChannel] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var guiding: Task<Void, Never>?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var frontTurn = 0
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var hydrated: [String: LivePlaylist] = [:]

    /// What the first page shows.
    struct Front: Sendable {
        var spotlight: [LiveChannel] = []
        var onNow: [LiveChannel] = []
        var rails: [ChannelRail] = []
        var ready = false
    }

    init(app: AppModel, profile: Profile, library: LiveLibrary, files: SealedFiles, titles: LiveTitleDesk) {
        self.app = app; self.profile = profile; self.library = library; self.files = files; self.titles = titles
        shelf = LiveShelf(store: files, profile: profile.syncId)
        activeId = shelf.choice("active")
        favorites = shelf.favorites
        favoriteIds = Set(shelf.favorites.map(\.id))
        pins = shelf.pins
        stats = shelf.stats
    }

    var active: PlaylistSource? { sources.first { $0.id == activeId } }
    /// Those with channels.
    var channelSources: [PlaylistSource] { sources.filter { $0.kind != .epg } }
    private var region: String { (app.setting("region")?.string).flatMap { $0.isEmpty ? nil : $0 } ?? "US" }
    private var languages: [String] {
        let l = (app.setting("preferredLanguages")?.array ?? []).compactMap(\.string)
        return l.isEmpty ? ["English"] : l
    }
    var relevance: GroupRelevance { GroupRelevance(region: region, languages: languages) }
    var container: Xtream.Container { app.setting("iptvLiveContainer")?.string == "m3u8" ? .m3u8 : .ts }
    private var offsetHours: Double { app.setting("iptvEpgOffsetHours")?.looseDouble ?? 0 }

    // MARK: While a page of it is open

    func appear() {
        viewers += 1
        guard viewers == 1 else { return }
        if known, active != nil, playlist == nil { load() }
        now = nowMs()
        ticking = Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(30))) != nil {
                guard let self else { return }
                now = nowMs()
                refreshFront()
            }
        }
        Task { await readSources() }
    }

    func disappear() {
        viewers -= 1
        if viewers == 0 { ticking?.cancel() }
    }

    /// The list as the account has it now; an active playlist that is gone gives way to the first.
    func readSources() async {
        let list = await app.trackers.playlists(profile.syncId, createdAt: profile.createdAt)
        let theirs = await app.trackers.borrowsPlaylists(profile.syncId)
        let next = list + localSources
        let first = !known, had = active
        sources = next; borrowed = theirs; known = true
        if active == nil {
            // Told apart from "was never chosen": the page starts on what has channels.
            select(channelSources.first?.id ?? sources.first?.id)
        } else if first || active?.url != had?.url || active?.epgUrl != had?.epgUrl { load() }
    }

    func select(_ id: String?) {
        activeId = id
        shelf.choose("active", id)
        clear()
        page.reset()
        over?.reset()
        load()
    }

    /// Nothing that was fetched is left: asked for anew when a page of it is open, else the next time.
    func reload() {
        clear()
        films.reload()
        if viewers > 0 { load() }
    }

    private func clear() {
        turn += 1; frontTurn += 1
        base = nil; playlist = nil; lineup = nil; topRows = []; home = nil; front = Front(); famous = []
        guide = nil; guideError = nil; guideLoading = false; refreshing = false
        guiding?.cancel()
        find()
    }

    // MARK: The playlist

    func load(force: Bool = false) {
        loading?.cancel()
        guard let s = active else { phase = .ready; return }
        prefs = shelf.groups(s.id)
        countries = shelf.countries(s.id)
        if playlist?.id != s.id { phase = .loading }
        let container = container
        loading = Task {
            var had = playlist?.id == s.id
            if !had, let kept = await library.kept(s), !Task.isCancelled { had = true; take(kept, s) }
            var fresh = false
            if had, let p = playlist { fresh = await library.isFresh(p) }
            if fresh, !force { return }
            if had { refreshing = true }
            defer { if !Task.isCancelled { refreshing = false } }
            do {
                let (p, found) = try await library.fetch(s, container: container)
                guard !Task.isCancelled else { return }
                if found != s { await learnt(found) }
                take(p, found)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                let why = (error as? LiveFailure) ?? LiveFailure(error.localizedDescription)
                log.notice("playlist not loaded")
                // An older copy is better than an error over the whole page.
                if had, !force { app.say(tr("Couldn't refresh this playlist. Showing the last copy."), "wifi.exclamationmark") } else { clear(); phase = .failed(why) }
            }
        }
    }

    private func take(_ p: LivePlaylist, _ s: PlaylistSource) {
        playlist = p
        derive(rebuild: true)
        loadGuide(s)
    }

    /// Where the playlist said its guide is, kept with it.
    private func learnt(_ s: PlaylistSource) async {
        if s.isLocal { saveLocal(localSources.map { $0.id == s.id ? s : $0 }) }
        else { await app.trackers.editPlaylists(profile.syncId) { $0.map { $0.id == s.id ? s : $0 } } }
        if let i = sources.firstIndex(where: { $0.id == s.id }) { sources[i] = s }
    }

    private struct Derived: Sendable {
        var base: Lineup.Base
        var lineup: Lineup
        var home: LiveHome
        var famous: [LiveChannel]
        var topRows: [TopRow]
    }

    @concurrent private nonisolated static func derived(_ p: LivePlaylist, base: Lineup.Base?, relevance: GroupRelevance, region: String, pins: [String], plays: [String: Int], prefs: GroupPrefs) async -> Derived {
        let base = base ?? Lineup.Base(p, relevance: relevance)
        let lineup = Lineup(base, pins: pins, plays: plays, prefs: prefs)
        let near = TopNetworks.inRegion(lineup.channels, region)
        var rows: [TopRow] = []
        for r in TopNetworks.rows(region: region) {
            let found = TopNetworks.resolve(near, r.networks)
            if !found.isEmpty { rows.append((r, found)) }
        }
        return Derived(base: base, lineup: lineup, home: LiveHome(lineup.channels), famous: TopNetworks.famous(rows.map(\.row), among: near), topRows: rows)
    }

    @concurrent private nonisolated static func matched(_ g: GuideIndex, _ p: LivePlaylist, _ offset: Double, _ overrides: [String: String]) async -> GuideMatch {
        GuideMatch(guide: g, channels: p.channels, offsetHours: offset, overrides: overrides)
    }

    /// The channels in the viewer's order, and what the pages are made of. `rebuild` when it is
    /// another playlist and not only another order.
    private func derive(rebuild: Bool) {
        guard let p = playlist else { return }
        turn += 1
        let mine = turn, had = rebuild ? nil : base, region = region, relevance = relevance
        let pins = pins, prefs = prefs, plays = stats.mapValues { $0.count ?? 0 }
        let index = guide?.guide, offset = offsetHours, overrides = shelf.overrides
        Task {
            let made = await Self.derived(p, base: had, relevance: relevance, region: region, pins: pins, plays: plays, prefs: prefs)
            var match: GuideMatch?
            if rebuild, let index { match = await Self.matched(index, p, offset, overrides) }
            guard mine == turn else { return }
            base = made.base; lineup = made.lineup; home = made.home; famous = made.famous; topRows = made.topRows
            if let match { guide = match }
            phase = .ready
            find()
            refreshFront()
        }
    }

    private func find() {
        page.find()
        over?.find()
    }

    private func refreshFront() {
        guard let home, let id = activeId else { return }
        frontTurn += 1
        let mine = frontTurn, stats = stats, favorites = favorites, guide = guide, now = now, pinned = prefs.pinned, countries = countries
        Task {
            let made = await Task.detached(priority: .userInitiated) {
                let m = home.mine(source: id, stats: stats, favorites: favorites)
                return Front(spotlight: home.spotlight(m, guide: guide, now: now), onNow: guide.map { home.onNow(m, guide: $0, now: now) } ?? [],
                             rails: home.rails(m, pinned: pinned, countries: countries), ready: true)
            }.value
            if mine == frontTurn { front = made }
        }
    }

    // MARK: The guide

    /// Its own guide, then those added by themselves.
    private func guideUrls(_ s: PlaylistSource) -> [String] {
        var seen = Set<String>()
        return (s.guideUrls + sources.filter { $0.kind == .epg }.map { $0.epgUrl ?? $0.url }).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var hasGuide: Bool { active.map { !guideUrls($0).isEmpty } ?? false }

    func loadGuide(_ s: PlaylistSource? = nil, force: Bool = false) {
        guard let s = s ?? active, let p = playlist else { return }
        guiding?.cancel()
        let urls = guideUrls(s)
        guideError = nil
        guard !urls.isEmpty else { guide = nil; guideLoading = false; return }
        guiding = Task {
            if let kept = await library.keptGuide(s.id, urls: urls), !Task.isCancelled {
                await match(kept, p)
                if !force, await library.isFresh(kept) { guideLoading = false; return }
            }
            guard !Task.isCancelled else { return }
            guideLoading = true
            defer { if !Task.isCancelled { guideLoading = false } }
            var why: String?
            do {
                // The first guide shows as it comes in.
                var progress: (@Sendable (GuideIndex) -> Void)?
                if guide == nil { progress = { part in Task { await self.arriving(part, p) } } }
                let g = try await library.fetchGuide(s.id, urls: urls, progress: progress)
                guard !Task.isCancelled else { return }
                await match(g, p)
                if !g.isEmpty { return }
            } catch is CancellationError { return } catch { why = (error as? LiveFailure)?.message ?? error.localizedDescription }
            guard !Task.isCancelled else { return }
            // Some panels have no whole guide but answer channel by channel.
            if guide?.guide.isEmpty ?? true, let short = await library.shortGuide(s, channels: lineup?.channels ?? p.channels), !Task.isCancelled {
                await match(short, p)
                return
            }
            if guide == nil, !Task.isCancelled { guideError = why }
        }
    }

    private func arriving(_ part: GuideIndex, _ p: LivePlaylist) async {
        guard guideLoading, playlist?.id == p.id else { return }
        await match(part, p)
    }

    private func match(_ g: GuideIndex, _ p: LivePlaylist) async {
        let offset = offsetHours, overrides = shelf.overrides
        let m = await Self.matched(g, p, offset, overrides)
        guard playlist?.id == p.id, !Task.isCancelled else { return }
        guide = m
        refreshFront()
    }

    /// Another guide channel for this one, picked by hand; nil goes back to what is found.
    func override(_ ch: LiveChannel, with id: String?) {
        shelf.override(ch.id, with: id)
        guide?.overrides = shelf.overrides
        refreshFront()
    }

    func settingsChanged(_ keys: Set<String>) {
        if keys.contains("iptvEpgOffsetHours") { guide?.offsetHours = offsetHours; refreshFront() }
        if !keys.isDisjoint(with: ["region", "preferredLanguages"]) { derive(rebuild: true) }
        if keys.contains("iptvLiveContainer"), active?.kind == .xtream { load(force: true) }
    }

    // MARK: What the viewer keeps

    func isFavorite(_ ch: LiveChannel) -> Bool { favoriteIds.contains(ch.id) }

    func toggleFavorite(_ ch: LiveChannel) {
        if favoriteIds.contains(ch.id) {
            favorites.removeAll { $0.id == ch.id }
        } else {
            favorites.append(KeptChannel(home?.channel(ch.id) ?? ch))
        }
        favoriteIds = Set(favorites.map(\.id))
        shelf.save(favorites: favorites)
        find()
        refreshFront()
    }

    func isPinned(_ ch: LiveChannel) -> Bool { pins.contains(ch.id) }

    func togglePin(_ ch: LiveChannel) {
        if let i = pins.firstIndex(of: ch.id) { pins.remove(at: i) } else { pins.insert(ch.id, at: 0) }
        shelf.save(pins: pins)
        derive(rebuild: false)
    }

    func change(_ edit: (inout GroupPrefs) -> Void) {
        guard let id = activeId else { return }
        edit(&prefs)
        shelf.save(groups: prefs, id)
        page.leaveHidden(); over?.leaveHidden()
        derive(rebuild: false)
    }

    func toggleCountry(_ code: String?) {
        guard let id = activeId else { return }
        if let code { if let i = countries.firstIndex(of: code) { countries.remove(at: i) } else { countries.append(code) } } else { countries = [] }
        shelf.save(countries: countries, id)
        refreshFront()
    }

    func played(_ ch: LiveChannel) {
        shelf.played(ch, now: nowMs())
        stats = shelf.stats
        refreshFront()
    }

    // MARK: Changing the list

    static let localKey = "harbor.iptv.local"
    var localPlaylists: [PlaylistSource] { localSources }
    private var localSources: [PlaylistSource] { Self.local(files, profile.syncId) }

    /// Playlists from files stay on this Mac: there is no address another device could fetch.
    static func local(_ files: SealedFiles, _ profile: String) -> [PlaylistSource] {
        (files.string("\(localKey).\(profile)").flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { j in
            guard var s = PlaylistSource(j) else { return nil }
            s.isLocal = true
            return s
        }
    }

    private func saveLocal(_ list: [PlaylistSource]) {
        files.set(JSON.array(list.map { .object($0.raw) }).serialized, for: "\(Self.localKey).\(profile.syncId)")
    }

    private func edit(_ change: @escaping @Sendable ([PlaylistSource]) -> [PlaylistSource]) async {
        saveLocal(change(localSources))
        if !borrowed { await app.trackers.editPlaylists(profile.syncId, change) }
        sources = await app.trackers.playlists(profile.syncId) + localSources
    }

    func add(_ form: PlaylistForm) {
        let made = form.entry(id: PlaylistSource.newId())
        Task {
            await app.trackers.editPlaylists(profile.syncId) { $0 + [made] }
            sources = await app.trackers.playlists(profile.syncId) + localSources
            if made.kind == .epg { loadGuide(force: true) } else { added(made.id) }
        }
    }

    /// Nil when it was taken in, or why not.
    func add(file: URL, name: String) async -> LiveFailure? {
        var made = PlaylistForm.file(id: PlaylistSource.newId(), name: name.isEmpty ? file.deletingPathExtension().lastPathComponent : name)
        made.isLocal = true
        let s = made
        do {
            let text = try await Task.detached {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                if size > 80 << 20 { throw LiveFailure("Playlist response exceeds the 80 MB limit.") }
                return try Data(contentsOf: file)
            }.value
            _ = try await library.adopt(s, text: text)
        } catch { return (error as? LiveFailure) ?? LiveFailure(error.localizedDescription) }
        saveLocal(localSources + [s])
        sources.append(s)
        added(s.id)
        return nil
    }

    private func added(_ id: String) {
        // Its films and series have a page of their own.
        if !app.flag("showPlaylistsTab") { app.change("showPlaylistsTab", .bool(true)) }
        select(id)
    }

    func save(_ form: PlaylistForm, over old: PlaylistSource) {
        Task {
            if old.isLocal {
                await edit { $0.map { s in
                    guard s.id == old.id else { return s }
                    var next = PlaylistForm.file(id: s.id, name: form.name)
                    next.isLocal = true
                    return next
                } }
                return
            }
            let next = form.entry(id: old.id, replacing: old)
            await edit { $0.map { $0.id == old.id ? next : $0 } }
            await library.forget(old.id)
            if activeId == old.id { clear(); load(force: true) } else if next.kind == .epg { loadGuide(force: true) }
        }
    }

    func remove(_ s: PlaylistSource) {
        Task {
            await edit { $0.filter { $0.id != s.id } }
            await library.forget(s.id)
            shelf.forget(source: s.id)
            favorites = shelf.favorites; favoriteIds = Set(favorites.map(\.id)); pins = shelf.pins; stats = shelf.stats
            if activeId == s.id { select(channelSources.first?.id ?? sources.first?.id) } else if s.kind == .epg { loadGuide(force: true) }
        }
    }

    /// Within its own kind: the account's come before this Mac's.
    func move(_ s: PlaylistSource, by step: Int?) {
        Task {
            await edit { list in
                var list = list
                guard let i = list.firstIndex(where: { $0.id == s.id }) else { return list }
                let to = step.map { i + $0 } ?? 0
                guard list.indices.contains(to), to != i else { return list }
                list.insert(list.remove(at: i), at: to)
                return list
            }
        }
    }

    func canMove(_ s: PlaylistSource, by step: Int) -> Bool {
        let kind = sources.filter { $0.isLocal == s.isLocal }
        guard let i = kind.firstIndex(where: { $0.id == s.id }) else { return false }
        return kind.indices.contains(i + step) && (s.isLocal || !borrowed)
    }

    func export() {
        guard let p = playlist, let s = active else { return }
        let panel = NSSavePanel()
        let safe = s.name.replacing(/[^A-Za-z0-9-]+/, with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        panel.nameFieldStringValue = "\(safe.isEmpty ? "playlist" : safe)-\(Date().formatted(.iso8601.year().month().day())).m3u"
        panel.allowedContentTypes = [UTType(filenameExtension: "m3u") ?? .plainText]
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return }
            Task.detached {
                do { try Data(M3U.write(p.channels, epgUrl: p.epgUrl).utf8).write(to: url, options: .atomic) } catch {
                    await MainActor.run { self.app.say(tr("Couldn't save the file"), "exclamationmark.triangle") }
                }
            }
        }
    }

    // MARK: Playing

    /// `slot`: a programme that is over, from the provider's archive where it has one.
    /// `docked`: small, over the page of the match it shows.
    func play(_ ch: LiveChannel, _ slot: GuideSlot? = nil, docked: Bool = false) {
        let ch = home?.channel(ch.id) ?? ch
        if seat == nil, app.extras.party.joined { return leaveParty(for: ch) { [weak self] in self?.play(ch, slot, docked: docked) } }
        if seat != nil, !docked { app.expandPlayer() }
        if let slot, let g = guide?.guide, let url = Catchup.url(ch, startMs: slot.startMs, endMs: slot.endMs, nowMs: nowMs()) {
            var r = LiveModel.request(ch, now: g.programme(slot), url: url, name: g.title(slot))
            r.replay = true
            tuned = ch
            if let seat { return seat.replay(ch, r) }
            return app.start(r)
        }
        if let seat { return seat.go(to: ch, from: seat.open ? neighbours(of: ch, in: seat.browse) : nil) }
        tuned = ch
        played(ch)
        app.start(LiveModel.request(ch, now: guide?.now(ch, nowMs()).current), docked: docked)
    }

    /// A room can't follow a channel: whoever wants one goes alone, if they say so (together-leave-for-live-modal.tsx).
    private func leaveParty(for ch: LiveChannel, then go: @escaping () -> Void) {
        app.desk.ask { [app] close in
            ConfirmDialog(title: tr("Watch Live TV?"),
                          text: tr("Live TV can't be synced in a watch party, so playing {name} will leave your party. Everyone else can keep watching together.", ["name": ch.name]),
                          action: tr("Leave & watch live"), danger: false, dismiss: tr("Stay in party"),
                          go: { app.extras.party.leave(); app.nextFrame(go) }, close: close)
        }
    }

    /// The channel a playback is of.
    func channel(of r: PlaybackRequest) -> LiveChannel? {
        let id = String(r.title.id.dropFirst("iptv:".count))
        return tuned?.id == id ? tuned : home?.channel(id) ?? favorites.first { $0.id == id }?.channel ?? stats[id]?.channel
    }

    /// The channels around one, as the viewer sees them: the list it was picked from, else its group.
    func neighbours(of ch: LiveChannel, in view: LiveBrowse) -> [LiveChannel] {
        if view.mode != .home, view.shown.contains(where: { $0.id == ch.id }) { return view.shown }
        guard let lineup, let g = ch.group else { return [ch] }
        let all = lineup.find(group: g, query: "")
        return all.contains { $0.id == ch.id } ? all : [ch]
    }

    /// Whether a programme that is over can still be watched.
    func canReplay(_ ch: LiveChannel, _ s: GuideSlot) -> Bool {
        s.endMs <= now && Catchup.url(home?.channel(ch.id) ?? ch, startMs: s.startMs, endMs: s.endMs, nowMs: now) != nil
    }

    static func title(_ ch: LiveChannel) -> TitleRef {
        TitleRef(id: "iptv:\(ch.id)", type: "tv", name: ch.name, poster: ch.art, background: ch.art, logo: ch.art,
                 description: ch.group.map { "Live channel: \($0)" } ?? "Live channel", releaseInfo: tr("Live"))
    }

    static func request(_ ch: LiveChannel, now: Programme?, url: String? = nil, name: String? = nil) -> PlaybackRequest {
        var t = title(ch)
        if let name { t.name = name }
        return PlaybackRequest(title: t, meta: nil, videoId: t.id, source: source(url ?? ch.url, title: now?.title ?? ch.name, from: ch.group ?? tr("Live"), headers: ch.headers), startMs: nil)
    }

    /// An address of a playlist as a source, with the headers the playlist asks for.
    static func source(_ url: String, title: String, from: String, headers: [String: String]) -> ParsedStream {
        var s = AddonStream(addonId: "", addonName: from)
        s.url = url
        s.title = title
        var hints = AddonStream.BehaviorHints()
        if !headers.isEmpty { hints.proxyHeaders = ["request": .object(JSON.Object(headers.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) }))] }
        s.behaviorHints = hints
        return StreamParser.parse(s)
    }
}

/// The form as it stands, and the playlist it changes.
struct PlaylistDraft: Identifiable {
    let id = UUID()
    var form = PlaylistForm()
    var of: PlaylistSource?
}

/// Holds Live TV for the profile that is in, and lets go of the one before.
@MainActor
final class LiveDesk {
    private unowned let app: AppModel
    private var current: LiveModel?
    private lazy var files = SealedFiles(folder: AppPaths.support.appending(path: "LiveTV"), secrets: app.secrets)
    /// Runs on whoever is in: a recording belongs to the Mac.
    private(set) lazy var recorder = Recorder(app: app)
    private lazy var library = LiveLibrary(files: files, guides: AppPaths.caches.appending(path: "guides"))

    private lazy var titles = LiveTitleDesk(app: app)

    init(app: AppModel) { self.app = app }

    /// Kids have no Live TV.
    var model: LiveModel? {
        guard let p = app.active, !p.kid else { return nil }
        if current?.profile.syncId != p.syncId { current = LiveModel(app: app, profile: p, library: library, files: files, titles: titles) }
        return current
    }

    func settingsChanged(_ keys: Set<String>) {
        current?.settingsChanged(keys)
        // Its entry is gone from the sidebar.
        if keys.contains("showPlaylistsTab"), app.place == .vod, !app.places.contains(.vod) { app.place = .home }
    }

    /// The account was read: its playlists may be others now.
    func accountRead() { if let c = current, c.known { Task { await c.readSources() } } }

    /// What can be fetched again; what somebody keeps, and playlists from files, stay.
    func clearCaches() async {
        await library.clear()
        await titles.clear()
        if let c = current, c.known { c.reload() }
    }

    func quit() async { await recorder.quit() }

    /// What is kept on this Mac for profiles that are gone.
    func forget(_ ids: Set<String>) async {
        if let c = current, ids.contains(c.profile.syncId) { current = nil }
        var others = Set<String>(), gone = Set<String>()
        for p in app.profiles where !ids.contains(p.syncId) { others.formUnion(await app.trackers.playlists(p.syncId).map(\.id)) }
        for id in ids {
            gone.formUnion(await app.trackers.playlists(id).map(\.id))
            gone.formUnion(LiveModel.local(files, id).map(\.id))
        }
        for id in gone.subtracting(others) { await library.forget(id) }
        for id in ids { LiveShelf.forget(profile: id, in: files); files.remove("\(LiveModel.localKey).\(id)") }
    }
}
