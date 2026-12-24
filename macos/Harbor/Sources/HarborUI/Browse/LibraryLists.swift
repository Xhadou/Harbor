import HarborKit
import Observation
import SwiftUI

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

/// Which of the tabs show; the library itself always does.
struct TabsMenu: View {
    let model: AppModel
    let tabs: [LibraryTab]
    let hidden: Set<String>

    var body: some View {
        PanelMenu {
            ForEach(tabs.filter { $0 != .saved }, id: \.self) { t in
                Toggle(t.title, isOn: Binding(get: { !hidden.contains(t.key) }, set: { on in
                    // Names this app has no tab for stay as they are.
                    let kept = (model.settings?["libraryHiddenTabs"]?.array ?? []).compactMap(\.text).filter { $0 != t.key }
                    withAnimation(Motion.quick) { model.change("libraryHiddenTabs", .array((on ? kept : kept + [t.key]).map(JSON.string))) }
                }))
            }
            .environment(\.panelStays, true)
        } label: { Label(tr("Tabs"), systemImage: "slider.horizontal.3") }
            .buttonStyle(PillButton())
            .fixedSize()
            .help(tr("Choose which tabs appear in your library"))
    }
}

// MARK: MyAnimeList and AniList

/// An anime list in its sections, each title with how far it is watched and what can be changed.
struct AnimeLists: View {
    let model: AppModel
    let session: BrowseSession
    let tracker: Tracker
    let shown: [TrackedList]
    let nav: CardNav
    let sizes: CardSizes

    static func row(_ t: Tracker, _ l: TrackedList) -> String { "\(t.name)-\(l.id)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            ForEach(shown) { list in
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(list.status == nil ? list.name : Self.word(list.name)).font(Typeface.heading).foregroundStyle(Theme.ink)
                        Text(verbatim: "\(list.items.count)").font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkSubtle).contentTransition(.numericText())
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(sizes.gridPoster), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 26) {
                        ForEach(list.items) { x in AnimeCard(model: model, session: session, tracker: tracker, title: x, id: CardID(row: Self.row(tracker, list), item: x.id), nav: nav, width: sizes.gridPoster) }
                    }
                }
                .id(Self.row(tracker, list))
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    static func word(_ s: String) -> String { Words.current.text(s) }
    static let words = [trKey("Watching"), trKey("Plan to Watch"), trKey("Completed"), trKey("Rewatching"), trKey("On Hold"), trKey("Dropped")]
}

private struct AnimeCard: View {
    let model: AppModel
    let session: BrowseSession
    let tracker: Tracker
    let title: TrackedTitle
    let id: CardID
    let nav: CardNav
    let width: CGFloat
    @Environment(\.cardLook) private var look

    var body: some View {
        let t = TitleRef(title.meta)
        VStack(alignment: .leading, spacing: 8) {
            CardButton(id: id, nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                PosterCard(title: t, width: width, lit: lit, caption: caption, bin: CardBin.Does(label: takes) { remove() })
                    .frame(height: look.height(poster: width * 1.5), alignment: .top)
                    .overlay(alignment: .topLeading) {
                        if title.isPrivate {
                            Image(systemName: "lock.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 26, height: 26).background(.black.opacity(0.6), in: .circle).padding(8).accessibilityLabel(tr("Private"))
                        }
                    }
            }
            .panelMenu {
                Button(tr("View details"), systemImage: "info.circle") { model.open(t) }
                PanelRule()
                changes
            }
            status
            progress
        }
    }

    private var caption: String? { title.meta.releaseInfo.flatMap { $0.isEmpty ? nil : $0 } }
    private var takes: String { tracker == .mal ? tr("Remove from MyAnimeList") : tr("Remove from AniList") }
    private func remove() { session.lists.remove(title, from: tracker, failed: sorry) }

    /// Where it stands on the list, and what else it could be.
    private var status: some View {
        PanelMenu { choices } label: {
            HStack(spacing: 6) {
                Text(AnimeLists.word((title.status ?? .planned).label)).lineLimit(1).contentTransition(.opacity)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle)
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).frame(width: width, height: 30).background(Theme.fillWell, in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var progress: some View {
        HStack(spacing: 0) {
            step("minus", tr("Decrease progress"), title.progress > 0) { set(title.progress - 1) }
            Text(verbatim: title.total.map { "\(title.progress) / \($0)" } ?? "\(title.progress)").monospacedDigit().contentTransition(.numericText(value: Double(title.progress)))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
            step("plus", tr("Increase progress"), title.total.map { title.progress < $0 } ?? true) { set(title.progress + 1) }
        }
        .frame(width: width, height: 30)
        .background(Theme.fillWell, in: .capsule)
    }

    private func step(_ symbol: String, _ label: String, _ can: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(can ? Theme.inkMuted : Theme.inkSubtle.opacity(0.5))
                .frame(width: 34, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!can).accessibilityLabel(label)
    }

    @ViewBuilder private var changes: some View {
        choices
        PanelRule()
        Button(takes, systemImage: "trash", role: .destructive) { remove() }
    }

    @ViewBuilder private var choices: some View {
        ForEach(TrackedStatus.choices(tracker), id: \.self) { s in
            Toggle(AnimeLists.word(s.label), isOn: Binding(get: { title.status == s }, set: { on in if on { change(status: s) } }))
        }
        if tracker == .aniList {
            PanelRule()
            Toggle(tr("Private"), isOn: Binding(get: { title.isPrivate }, set: { change(isPrivate: $0) }))
        }
    }

    private func set(_ n: Int) { change(progress: n) }

    private func change(status: TrackedStatus? = nil, progress: Int? = nil, isPrivate: Bool? = nil) {
        session.lists.change(title, on: tracker, status: status, progress: progress, isPrivate: isPrivate, failed: sorry)
    }

    private func sorry() { model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle") }
}

// MARK: TorBox

/// The finished downloads in the profile's TorBox. One with a single video plays at once; one with
/// more opens to its files, and the way back slides them out again.
struct CloudFiles: View {
    let model: AppModel
    let lists: ListsModel
    let nav: CardNav
    let text: String
    @State private var starting: String?

    static let row = "cloud"
    /// What the keys go through.
    static func shown(_ lists: ListsModel, _ text: String) -> [String] {
        if let i = lists.folder { return i.videos.filter { matches($0.name, text) }.map { "\(i.id):\($0.id)" } }
        return lists.cloud.filter { matches($0.name, text) }.map(\.id)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Row: Identifiable {
        var id: String
        var name: String
        var detail: String
        var symbol: String
        var run: @MainActor () -> Void
    }

    var body: some View {
        let folder = lists.folder
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if folder != nil {
                    Button { move(nil) } label: { Image(systemName: "chevron.backward").font(.system(size: 13, weight: .semibold)) }
                        .buttonStyle(PillButton()).accessibilityLabel(tr("Back")).transition(.opacity)
                }
                Text(folder?.name ?? "TorBox").font(Typeface.heading).foregroundStyle(Theme.ink).lineLimit(1).contentTransition(.opacity)
                Text(verbatim: "\(folder?.videos.count ?? lists.cloud.count)").font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                Spacer(minLength: 0)
                Button { Task { await lists.load(.torbox) } } label: { Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(PillButton()).accessibilityLabel(tr("Refresh"))
            }
            ZStack(alignment: .top) {
                if let folder { list(rows(of: folder)).transition(side(.trailing)) } else { list(items).transition(side(.leading)) }
            }
            .clipped()
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private func side(_ edge: Edge) -> AnyTransition { reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity) }

    private func move(_ to: TorBoxCloud.Item?) { withAnimation(Motion.pick(to == nil ? Motion.close : Motion.open, reduce: reduceMotion)) { lists.folder = to } }

    private func matches(_ s: String) -> Bool { Self.matches(s, text) }
    private static func matches(_ s: String, _ text: String) -> Bool { let q = text.trimmingCharacters(in: .whitespaces); return q.isEmpty || s.localizedCaseInsensitiveContains(q) }

    private var items: [Row] {
        lists.cloud.filter { matches($0.name) }.map { i in
            let one = i.videos.count == 1
            return Row(id: i.id, name: i.name, detail: one ? size(i.videos[0].size) : tr("{n} videos", ["n": i.videos.count]), symbol: one ? "play.fill" : "folder") {
                if one { play(i, i.videos[0]) } else { move(i) }
            }
        }
    }

    private func rows(of i: TorBoxCloud.Item) -> [Row] {
        i.videos.filter { matches($0.name) }.map { f in Row(id: "\(i.id):\(f.id)", name: f.short, detail: size(f.size), symbol: "play.fill") { play(i, f) } }
    }

    @ViewBuilder private func list(_ rows: [Row]) -> some View {
        LazyVStack(spacing: 2) {
            ForEach(rows) { r in
                let at = CardID(row: Self.row, item: r.id), _ = nav.pressing(at, r.run)
                Button(action: r.run) {
                    HStack(spacing: 14) {
                        ZStack {
                            if starting == r.id || starting?.hasPrefix(r.id + ":") == true { ProgressView().controlSize(.small) } else { Image(systemName: r.symbol).font(.system(size: 14)).foregroundStyle(Theme.inkMuted) }
                        }
                        .frame(width: 22)
                        Text(r.name).font(Typeface.lead).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 12)
                        Text(r.detail).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                    }
                    .padding(.horizontal, 14).frame(height: 46)
                }
                .buttonStyle(ListRowStyle(lit: nav.lit(at)))
                .onHover { nav.hover(at, $0) }
                .id(at.key)
            }
        }
    }

    private func size(_ bytes: Int) -> String { bytes > 0 ? Int64(bytes).formatted(.byteCount(style: .file).locale(Locale(identifier: Words.current.language))) : "" }

    private func play(_ i: TorBoxCloud.Item, _ f: TorBoxCloud.File) {
        guard let torbox = lists.torbox, starting == nil else { return }
        let id = "\(i.id):\(f.id)"
        starting = id
        Task {
            defer { starting = nil }
            do {
                let url = try await torbox.link(i, f)
                let title = TitleRef(Meta(id: "torbox:\(id)", type: "movie", name: f.short))
                model.start(PlaybackRequest(cloud: title, url: url, addon: "TorBox", file: f.name, startMs: model.cloudPlace(title.id)))
            } catch is CancellationError {
            } catch { model.say(tr("Couldn't play this file"), "exclamationmark.triangle") }
        }
    }
}

private struct ListRowStyle: ButtonStyle {
    let lit: Lit
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.fill : lit.on ? Theme.fillWell : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
            .animation(Motion.quick, value: lit.on)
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
