import HarborKit
import Observation
import SwiftUI

enum LibraryTab: Hashable { case saved, history, local, servers, torbox, groups, trakt, aniList, mal, simkl, publicMeta, letterboxd }

/// What a profile has with the services it is connected to: its Trakt and Simkl lists, its anime
/// lists, which can be changed here, and the files in its TorBox.
@MainActor
@Observable
final class ListsModel {
    enum Phase: Equatable { case loading, ready, failed }

    private(set) var connected: Set<Tracker> = []
    private(set) var phase: [LibraryTab: Phase] = [:]
    private(set) var watchlist: [LibraryEntry] = []
    private(set) var history: [LibraryEntry] = []
    /// What Trakt has on its watchlist, and Simkl as planned.
    private(set) var onTrakt: [ListedTitle] = []
    private var onSimkl: [ListedTitle] = []
    @ObservationIgnored private var savedAt: ContinuousClock.Instant?
    var elsewhere: [ListedTitle] { onTrakt + onSimkl }
    private(set) var simkl = SimklLists()
    private(set) var anime: [Tracker: [TrackedList]] = [:]
    private(set) var cloud: [TorBoxCloud.Item] = []
    private(set) var cloudRefused = false

    /// Trakt is being read for the library or the history.
    private(set) var syncing = false
    /// Which of Simkl's lists is shown.
    var simklKind = SimklKind.movies
    var simklStatus = TrackedStatus.planned
    /// The download whose files are listed.
    var folder: TorBoxCloud.Item?

    enum SimklKind: Hashable { case movies, shows, anime }

    @ObservationIgnored let lists: TrackerLists
    @ObservationIgnored private let trackers: Trackers
    @ObservationIgnored private let profile: String
    @ObservationIgnored private let kid: Bool
    @ObservationIgnored let torbox: TorBoxCloud?
    @ObservationIgnored let sites: SiteLists
    /// The changes on their way, by the anime's number: quick presses go out as one.
    @ObservationIgnored private var sending: [Int: Task<Void, Never>] = [:]

    init(trackers: Trackers, profile: Profile, sites: SiteDesk, torbox: TorBoxCloud?, naming: AnimeNaming) {
        lists = TrackerLists(trackers, profile: profile.syncId, kept: FileStore("lists"), naming: naming)
        self.trackers = trackers
        self.profile = profile.syncId
        kid = profile.kid
        self.torbox = torbox
        self.sites = SiteLists(sites, profile: profile.syncId)
    }

    /// Nothing here is rated for a child, so a kids profile has none of it.
    func connect() async {
        guard !kid else { return }
        var found: Set<Tracker> = []
        for t in Tracker.allCases where await trackers.session(profile, t) != nil { found.insert(t) }
        if found != connected { withAnimation(Motion.quick) { connected = found } }
    }

    /// Reads what is saved at the trackers, not again within ten minutes. True when it is different.
    func readSaved(again: Bool = false) async -> Bool {
        if !again, let savedAt, .now - savedAt < .seconds(600) { return false }
        savedAt = .now
        syncing = connected.contains(.trakt)
        defer { withAnimation(Motion.quick) { syncing = false } }
        async let a = connected.contains(.trakt) ? try? await lists.traktWatchlist() : []
        async let b = connected.contains(.simkl) ? try? await lists.simklPlanned() : []
        let (trakt, simkl) = await (a, b), before = elsewhere
        if let trakt, trakt != onTrakt { withAnimation(Motion.quick) { onTrakt = trakt } }
        if let simkl { onSimkl = simkl }
        return elsewhere != before
    }

    /// Saved or taken out here: said at once, before the trackers have it.
    func changed(_ t: ListedTitle, _ on: Bool) -> Bool {
        let ids = Set(t.ids), before = elsewhere
        withAnimation(Motion.quick) {
            onTrakt.removeAll { !ids.isDisjoint(with: $0.ids) }
            if !on { onSimkl.removeAll { !ids.isDisjoint(with: $0.ids) } } else if connected.contains(.trakt), !t.isAnime { onTrakt.insert(t, at: 0) }
        }
        return elsewhere != before
    }

    func phase(_ tab: LibraryTab) -> Phase { phase[tab] ?? .loading }

    /// Asked for each time its tab is opened; what was there stays while it is.
    func load(_ tab: LibraryTab) async {
        guard !kid else { return }
        if phase[tab] == .failed { phase[tab] = .loading }
        do {
            switch tab {
            case .saved, .local, .servers, .groups: return
            case .history:
                await connect()
                guard connected.contains(.trakt) else { return }
                withAnimation(Motion.quick) { syncing = true }
                defer { withAnimation(Motion.quick) { syncing = false } }
                guard let found = try? await lists.trakt() else { return }
                withAnimation(Motion.quick) { watchlist = found.watchlist.map(\.saved); history = found.history.map(\.saved) }
            case .trakt:
                let found = try await lists.trakt()
                show(tab) { watchlist = found.watchlist.map(\.saved); history = found.history.map(\.saved) }
            case .simkl:
                if phase[tab] == nil, let kept = await lists.simklKept() { show(tab) { simkl = kept } }
                let found = try await lists.simkl()
                show(tab) { simkl = found }
                // Seasons and films under another name, where Simkl says they belong together.
                if let joined = await lists.simklJoined(), !Task.isCancelled { withAnimation(Motion.open) { simkl.anime = joined } }
            case .mal, .aniList:
                let t: Tracker = tab == .mal ? .mal : .aniList
                let found = try await lists.anime(t)
                if sending.isEmpty { show(tab) { anime[t] = found } }
            case .publicMeta: show(tab, try await sites.readPublicMeta())
            case .letterboxd: show(tab, try await sites.readLetterboxd())
            case .torbox:
                guard let torbox else { return }
                cloudRefused = false
                let found = try await torbox.items()
                show(tab) { cloud = found; folder = folder.flatMap { f in found.first { $0.id == f.id } } }
            }
        } catch is CancellationError {
        } catch {
            cloudRefused = tab == .torbox && error as? TorBoxCloud.Failure == .key
            if phase[tab] != .ready { withAnimation(Motion.quick) { phase[tab] = .failed } }
        }
    }

    private func show(_ tab: LibraryTab, _ change: () -> Void) {
        withAnimation(Motion.quick) { change(); phase[tab] = .ready }
    }

    var simklEntries: [TrackedTitle] {
        switch simklKind { case .movies: simkl.movies; case .shows: simkl.shows; case .anime: simkl.anime }
    }

    /// A film is planned, seen or dropped.
    var simklStatuses: [TrackedStatus] { simklKind == .movies ? [.planned, .completed, .dropped] : TrackedStatus.sections }

    // MARK: Changing an anime list

    func change(_ x: TrackedTitle, on t: Tracker, status: TrackedStatus? = nil, progress: Int? = nil, isPrivate: Bool? = nil, failed: @escaping () -> Void) {
        let before = find(x.media, t) ?? x
        put(t, x.media) { e in
            if let status { e.status = status; if status == .completed, let all = e.total { e.progress = all } }
            if let progress { e.progress = progress }
            if let isPrivate { e.isPrivate = isPrivate }
        }
        let earlier = sending[x.media]
        if progress != nil { earlier?.cancel() }
        let me = Task { [lists] in
            if progress != nil { guard (try? await Task.sleep(for: .milliseconds(600))) != nil else { return } } else { await earlier?.value }
            do {
                let saved = try await lists.set(x, on: t, status: status, progress: progress, isPrivate: isPrivate)
                guard !Task.isCancelled else { return }
                put(t, x.media) { $0.status = saved.status; $0.progress = saved.progress; $0.isPrivate = saved.isPrivate }
            } catch {
                guard !Task.isCancelled else { return }
                put(t, x.media) { $0 = before }
                failed()
            }
            sending[x.media] = nil
        }
        sending[x.media] = me
    }

    func remove(_ x: TrackedTitle, from t: Tracker, failed: @escaping () -> Void) {
        let before = anime[t]
        withAnimation(Motion.quick) { anime[t] = anime[t]?.map { l in var l = l; l.items.removeAll { $0.media == x.media }; return l } }
        Task { [lists] in
            do { try await lists.remove(x, from: t) } catch {
                withAnimation(Motion.quick) { anime[t] = before }
                failed()
            }
        }
    }

    private func find(_ media: Int, _ t: Tracker) -> TrackedTitle? { anime[t]?.lazy.flatMap(\.items).first { $0.media == media } }

    /// Changes the entry in every list it stands in, and puts it in the section of its status.
    private func put(_ t: Tracker, _ media: Int, _ change: (inout TrackedTitle) -> Void) {
        guard var all = anime[t], var x = find(media, t) else { return }
        change(&x)
        for i in all.indices {
            let at = all[i].items.firstIndex { $0.media == media }
            if let status = all[i].status, status != x.status?.section {
                if let at { all[i].items.remove(at: at) }
            } else if let at { all[i].items[at] = x } else if all[i].status != nil { all[i].items.insert(x, at: 0) }
        }
        withAnimation(Motion.quick) { anime[t] = all }
    }
}

extension LibraryTab {
    static let order: [LibraryTab] = [.saved, .history, .local, .servers, .torbox, .groups, .trakt, .aniList, .mal, .simkl, .publicMeta, .letterboxd]

    var tracker: Tracker? {
        switch self {
        case .trakt: .trakt
        case .simkl: .simkl
        case .mal: .mal
        case .aniList: .aniList
        case .saved, .history, .local, .servers, .torbox, .groups, .publicMeta, .letterboxd: nil
        }
    }

    var title: String {
        switch self {
        case .saved: tr("Library")
        case .history: tr("History")
        case .local: tr("Local")
        case .servers: tr("Media Servers")
        case .torbox: "TorBox"
        case .groups: tr("My Groups")
        case .mal: "MAL"
        case .publicMeta: "PublicMetaDB"
        case .letterboxd: "Letterboxd"
        default: tracker!.label
        }
    }

    /// Its name in `libraryHiddenTabs` (tab-visibility.ts).
    var key: String {
        switch self {
        case .saved: "library"
        case .history: "history"
        case .local: "local"
        case .servers: "media-servers"
        case .torbox: "torbox"
        case .groups: "groups"
        case .publicMeta: "publicmetadb"
        case .letterboxd: "letterboxd"
        default: tracker!.name
        }
    }
}

/// Where a file of the viewer's own was left. It is no title, so it is kept on this Mac alone:
/// never in the library, Continue Watching or on a tracker.
extension AppModel {
    nonisolated static func isCloudFile(_ id: String) -> Bool { id.hasPrefix("torbox:") || id.hasPrefix("local:") || PastedLink.isOwnId(id) }

    private var cloudKey: String { "cloudPlaces.\(active?.syncId ?? "")" }

    private var cloudPlaces: [String: Int] {
        get { store.string(cloudKey).flatMap { try? JSONDecoder().decode([String: Int].self, from: Data($0.utf8)) } ?? [:] }
        set { if let d = try? JSONEncoder().encode(newValue) { store.set(String(decoding: d, as: UTF8.self), for: cloudKey) } }
    }

    func cloudPlace(_ id: String) -> Int? { flag("resumePlayback") ? cloudPlaces[id] : nil }

    func keepCloudPlace(_ id: String, offsetMs: Int, durationMs: Int) {
        guard !PastedLink.isOwnId(id) else { return }
        cloudPlaces[id] = positionFinished(timeOffset: offsetMs, duration: durationMs, point: nil) ? nil : offsetMs
    }
}
