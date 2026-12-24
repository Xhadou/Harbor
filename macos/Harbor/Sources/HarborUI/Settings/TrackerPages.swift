import AppKit
import HarborKit
import SwiftUI

// Settings › Trackers: a tab for each service, whose sign-in the profile uses, who is signed in and
// what the service is told (trackers-panel.tsx and its panels).

extension AppModel {
    func connected(_ t: Tracker) -> Bool { center.connections[t]?.connected == true }
    /// MyAnimeList needs an app of this build's own; without one there is nothing to connect with.
    func offers(_ t: Tracker) -> Bool { t != .mal || !BrowserSignIn.malClientId.isEmpty || connected(.mal) }

    /// "2 of 6 connected", once one is.
    var trackersConnected: String? {
        let all = SettingsCatalog.trackerTabs.filter { $0.shown(self) }, on = all.count { $0.dot(self) }
        return on == 0 ? nil : tr("{n} of {total} connected", ["n": on, "total": all.count])
    }
}

extension Tracker {
    var logo: String { "services/\(name).\(self == .trakt ? "svg" : "png")" }

    fileprivate var home: String {
        switch self {
        case .trakt: "https://trakt.tv"
        case .simkl: "https://simkl.com"
        case .mal: "https://myanimelist.net"
        case .aniList: "https://anilist.co"
        }
    }

    fileprivate func page(of name: String) -> URL? {
        guard let n = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.!~*'()"))) else { return nil }
        return switch self {
        case .trakt: URL(string: "https://trakt.tv/users/\(n)")
        case .simkl: URL(string: "https://simkl.com/\(n)")
        case .mal: URL(string: "https://myanimelist.net/profile/\(n)")
        case .aniList: URL(string: "https://anilist.co/user/\(n)")
        }
    }
}

/// A tracker's logo from the released app's files.
struct TrackerLogo: View {
    let file: String
    let size: CGFloat
    var body: some View {
        if let i = BundledArt.image(file) { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size).accessibilityHidden(true) }
    }
}

/// The top of a tracker's tab: whose sign-in, then who is signed in, or the way to connect.
struct TrackerPart: View {
    let model: AppModel
    let tracker: Tracker
    /// Pictures already asked for, for as long as the app runs.
    private static var faces: [String: String] = [:]
    @State private var face: String?

    private static let about: [Tracker: String] = [
        .trakt: trKey("Track what you watch, bring in your watchlist, and see recommendations on Home. Connect with a short code at trakt.tv."),
        .simkl: trKey("Keep your movie, show, and anime lists in sync. Connect with a short code to update Simkl as you watch."),
        .mal: trKey("Bring your anime list into Harbor and update your episode count as you watch. Your existing progress is kept."),
        .aniList: trKey("Browse your anime lists in Harbor and update your episode progress as you watch. Sign in to AniList to connect."),
    ]
    private static let works: [Tracker: String] = [
        .trakt: trKey("Harbor scrobbles your playback to Trakt and keeps your watchlist in sync."),
        .simkl: trKey("Harbor will mark what you finish as watched on Simkl and sync your plan-to-watch list."),
        .mal: trKey("Harbor keeps your MyAnimeList watch progress in sync."),
        .aniList: trKey("Harbor shows your AniList lists on the Anime page and keeps your progress in sync."),
    ]
    private static let leaving: [Tracker: String] = [
        .trakt: trKey("Disconnect Trakt? Scrobbles and syncs will stop until you reconnect."),
        .simkl: trKey("Disconnect Simkl? Syncing will stop until you reconnect."),
        .mal: trKey("Disconnect MyAnimeList? Your progress will stop syncing until you reconnect."),
        .aniList: trKey("Disconnect AniList? Your lists will stop showing on the Anime page until you reconnect."),
    ]

    var body: some View {
        let state = model.center.connections[tracker] ?? Connection(own: true, connected: false, name: nil)
        VStack(alignment: .leading, spacing: 12) {
            SettingHeading(title: tracker.label, subtitle: tr((state.connected ? Self.works : Self.about)[tracker] ?? ""))
            SettingLines {
                if !model.isMain, let other = model.primary {
                    SettingLine(id: "\(tracker.name).whose", title: tr("Account"),
                                desc: state.own ? nil : state.connected ? tr("Using {name}'s connection.", ["name": other.name]) : tr("{name} hasn't connected this yet.", ["name": other.name]),
                                step: { use($0 > 0) }) {
                        Segments(options: [(false, tr("Use {name}'s", ["name": other.name])), (true, tr("Use my own"))], picked: state.own, pick: use)
                    }
                }
                if state.connected {
                    who(state)
                    if face != nil { wearing }
                } else {
                    SettingLine(id: "tracker.\(tracker.name)", title: tr("Not connected"), press: state.own ? { connect() } : nil) {
                        logo(nil)
                    } control: {
                        if state.own { Button(tr("Connect {service}", ["service": tracker.label]), action: connect).buttonStyle(.settingMain) }
                    }
                    SettingLine(id: "\(tracker.name).about", title: tr("About {service}", ["service": tracker.label]), press: { open(URL(string: tracker.home)) }) {
                        SettingIcon(symbol: "arrow.up.forward", label: tr("About {service}", ["service": tracker.label])) { open(URL(string: tracker.home)) }
                    }
                }
            }
        }
        .animation(Motion.quick, value: state)
        .task(id: model.active?.syncId) { await model.readConnections() }
        .task(id: state.connected ? "\(model.active?.syncId ?? "").\(state.own).\(state.name ?? "")" : "") { await look(state) }
    }

    private func who(_ state: Connection) -> some View {
        let since = state.since.map { s in let a = trackerAge(s); return tr("Authorized {when}", ["when": tr(a.text, ["n": a.n])]) }
        let profile = state.name.flatMap(tracker.page(of:))
        return SettingLine(id: "tracker.\(tracker.name)", title: state.name.map { "@" + $0 } ?? tr("Connected"), desc: [tracker.label, since].compactMap { $0 }.joined(separator: " · ")) {
            logo(face)
        } control: {
            if let profile { Button(tr("Open profile")) { open(profile) }.buttonStyle(.setting) }
            if state.own { Button(tr("Disconnect"), action: leave).buttonStyle(.setting) }
        }
    }

    private var wearing: some View {
        let on = model.flag(tracker.wears), words: (String, String) = switch tracker {
        case .trakt: (tr("Use my Trakt avatar as my Harbor avatar"), tr("Wear your Trakt profile picture across Harbor instead of the default."))
        case .simkl: (tr("Use my Simkl avatar as my Harbor avatar"), tr("Wear your Simkl profile picture across Harbor instead of the default."))
        case .mal: (tr("Use MyAnimeList avatar"), tr("Set your MyAnimeList profile picture as your Harbor avatar."))
        case .aniList: (tr("Use my AniList avatar as my Harbor avatar"), tr("Show your AniList profile picture as your Harbor avatar."))
        }
        return SettingLine(id: "\(tracker.name).picture", title: words.0, desc: words.1, press: { wear(!on) }, step: { wear($0 > 0) }) {
            WhiteSwitch(on: on) { wear(!on) }
        }
    }

    private func wear(_ on: Bool) {
        guard on != model.flag(tracker.wears), let p = model.active else { return }
        let model = model, t = tracker
        Task { await model.wear(t, on, p) }
    }

    /// The person's picture with the service's logo at its corner, or the logo alone.
    private func logo(_ face: String?) -> some View {
        ZStack {
            Circle().fill(Theme.elevated)
            TrackerLogo(file: tracker.logo, size: 28)
            if let face { RemoteImage(face, width: 56, height: 56).clipShape(.circle).transition(.opacity) }
        }
        .frame(width: 56, height: 56)
        .overlay(alignment: .bottomTrailing) {
            if face != nil { TrackerLogo(file: tracker.logo, size: 15).padding(4).background(Theme.elevated, in: .circle).offset(x: 3, y: 3).transition(.opacity) }
        }
        .animation(Motion.quick, value: face)
        .accessibilityHidden(true)
    }

    private func look(_ state: Connection) async {
        guard state.connected, let p = model.active else { face = nil; return }
        let key = "\(p.syncId).\(state.own).\(tracker.name).\(state.name ?? "")"
        if let known = Self.faces[key] { face = known; return }
        face = nil
        guard let found = await model.trackers.face(p.syncId, tracker), !Task.isCancelled else { return }
        Self.faces[key] = found
        face = found
    }

    private func open(_ page: URL?) { if let page { NSWorkspace.shared.open(page) } }

    private func use(_ own: Bool) {
        let model = model, key = tracker.key
        Task { await model.useOwn(key, own) }
    }

    private func leave() {
        let model = model, t = tracker
        model.center.confirm(tr("Disconnect"), tr(Self.leaving[t] ?? ""), tr("Disconnect")) {
            if model.flag(t.wears), let p = model.active { model.wear(nil, p) }
            await model.disconnect(t)
        }
    }

    private func connect() {
        let model = model, t = tracker
        switch t {
        case .trakt, .simkl: model.center.ask { close in DeviceCodeDialog(model: model, tracker: t, close: close) }
        case .mal: model.center.ask { close in MalDialog(model: model, close: close) }
        case .aniList:
            BrowserSignIn.open(BrowserSignIn.aniListPage)
            model.center.ask { close in
                CodeDialog(title: tr("Connect {service}", ["service": t.label]), text: tr("A browser tab opened on AniList. Approve Harbor there, then copy the address from the top of that tab (or the token, if it shows one) and paste it below."), placeholder: tr("Paste the address or token from AniList"), secure: true, go: { typed in
                    guard let p = model.active else { return nil }
                    let why = await model.trackers.signedIn(p.syncId, .aniList, answer: BrowserSignIn.aniListToken(typed))
                    await model.readConnections()
                    return why.map { tr($0) }
                }, close: close)
            }
        }
    }
}

// MARK: The watchlist, there and back

/// Copies the profile's library to Trakt's watchlist, or Trakt's into the library (watchlist-sync.tsx).
/// Lives with the session, so it goes on while another tab is looked at.
@MainActor
@Observable
final class WatchlistMover {
    enum Way { case out, back }
    enum Now: Equatable { case idle, reading(Way), moving(String), done(String, good: Bool) }

    private(set) var now = Now.idle
    @ObservationIgnored private unowned let browse: BrowseSession

    init(_ browse: BrowseSession) { self.browse = browse }

    var busy: Bool { switch now { case .idle, .done: false; default: true } }

    private func turn(_ next: Now) { withAnimation(Motion.quick) { now = next } }
    func dismiss() { turn(.idle) }

    private func failed(_ e: Error) {
        let w = WatchlistMove.words(e)
        turn(.done(tr(w.text, ["n": w.n]), good: false))
    }

    func export(_ center: SettingsCenter) {
        guard !busy else { return }
        turn(.reading(.out))
        Task {
            guard let mine = try? await browse.titles.load() else { return turn(.done(tr("Couldn't read your watchlist. Try again."), good: false)) }
            let plan = WatchlistMove(mine.saved.map { e in (id: e.ids.first { $0.hasPrefix("tt") } ?? e.id, type: e.item.type) })
            if plan.count == 0 {
                return turn(.done(plan.anime > 0 ? tr("Nothing to send. All {n} watchlist items are anime, which Trakt can't track.", ["n": plan.anime])
                    : tr("Your watchlist is empty, nothing to send."), good: false))
            }
            turn(.idle)
            var text = tr("Add {n} titles from your Harbor watchlist to Trakt? Trakt skips any it already has.", ["n": plan.count])
            if plan.anime > 0 { text += "\n" + tr("{n} anime titles will be left out (Trakt has no IDs for them).", ["n": plan.anime]) }
            center.confirm(tr("Export to Trakt"), text, tr("Continue"), danger: false) { [self] in Task { await send(plan) } }
        }
    }

    private func send(_ plan: WatchlistMove) async {
        turn(.moving(tr("Sending to Trakt…")))
        do {
            let sent = try await browse.lists.lists.export(plan)
            var bits = [tr("Sent {n} to Trakt", ["n": sent])]
            if plan.anime > 0 { bits.append(tr("skipped {n} anime", ["n": plan.anime])) }
            if plan.count > sent { bits.append(tr("{n} not matched", ["n": plan.count - sent])) }
            turn(.done(bits.joined(separator: " · "), good: true))
            await browse.readElsewhere(again: true)
        } catch { failed(error) }
    }

    func bring(_ center: SettingsCenter) {
        guard !busy else { return }
        turn(.reading(.back))
        Task {
            do {
                let found = try await browse.lists.lists.traktWatchlist().compactMap(\.meta)
                if found.isEmpty { return turn(.done(tr("Your Trakt watchlist is empty, nothing to import."), good: false)) }
                turn(.idle)
                center.confirm(tr("Import from Trakt"), tr("Add {n} titles from your Trakt watchlist to Harbor?", ["n": found.count]), tr("Continue"), danger: false) { [self] in Task { await keep(found) } }
            } catch { failed(error) }
        }
    }

    private func keep(_ found: [Meta]) async {
        turn(.moving(tr("Importing {done} / {total}", ["done": 0, "total": found.count])))
        do {
            let n = try await browse.titles.add(found) { done, all in
                await MainActor.run { self.now = .moving(tr("Importing {done} / {total}", ["done": done, "total": all])) }
            }
            Task { await browse.loadLibrary() }
            turn(.done(tr("Added {n} to your Harbor watchlist", ["n": n]), good: true))
        } catch is TitleLibrary.Locked {
            turn(.done(tr("Something went wrong. Try again."), good: false))
        } catch { turn(.done(tr("Couldn't read your watchlist. Try again."), good: false)) }
    }
}

struct WatchlistMovePart: View {
    let model: AppModel

    var body: some View {
        if let mover = model.browse?.mover {
            SettingLines {
                line("trakt.export", tr("Export to Trakt"), tr("Send every title in your Harbor watchlist up to Trakt. Safe to run again, Trakt skips anything it already has."),
                     tr("Export"), mover, .out) { mover.export(model.center) }
                line("trakt.import", tr("Import from Trakt"), tr("Pull every title on your Trakt watchlist into Harbor. Anything already saved is left alone."),
                     tr("Import"), mover, .back) { mover.bring(model.center) }
                switch mover.now {
                case .idle, .reading: EmptyView()
                case .moving(let text):
                    HStack(spacing: 12) { ProgressView().controlSize(.small); words(text) }.padding(14).transition(.opacity)
                case .done(let text, let good):
                    HStack(spacing: 12) {
                        Image(systemName: good ? "checkmark" : "info.circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(good ? Theme.success : Theme.inkMuted)
                        words(text)
                        Spacer(minLength: 12)
                        Button(tr("Done")) { mover.dismiss() }.buttonStyle(.setting)
                    }
                    .padding(14)
                    .transition(.opacity)
                }
            }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.system(size: 13.5)).monospacedDigit().foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ id: String, _ title: String, _ desc: String, _ action: String, _ mover: WatchlistMover, _ way: WatchlistMover.Way, _ go: @escaping () -> Void) -> some View {
        SettingLine(id: id, title: title, desc: desc, press: mover.busy ? nil : go) {
            Button(action: go) { ZStack { Text(action).opacity(mover.now == .reading(way) ? 0 : 1); if mover.now == .reading(way) { ProgressView().controlSize(.small) } } }
                .buttonStyle(.setting).disabled(mover.busy)
        }
    }
}

// MARK: Rows

extension SettingsCatalog {
    static let trackers = SettingsPage(id: "trackers", label: trKey("Trackers"), symbol: "arrow.triangle.2.circlepath", says: { $0.trackersConnected }, tabs: trackerTabs)

    static let trackerTabs: [SettingsTab] = [
        SettingsTab(id: "trakt", label: "Trakt", sections: [
            top(.trakt),
            SettingsSection(title: trKey("Move your watchlist"), subtitle: trKey("Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor."),
                            rows: [toggle("trakt.export", trKey("Export to Trakt")), toggle("trakt.import", trKey("Import from Trakt"))],
                            view: .made { AnyView(WatchlistMovePart(model: $0)) }, shown: { $0.connected(.trakt) }),
            SettingsSection(title: trKey("Comments"), subtitle: trKey("Comments and reviews posted by other Trakt members."), rows: [
                toggle("showTraktComments", trKey("Show comments on detail pages"),
                       trKey("Adds a comments section to movie, show, and episode pages. No Trakt account needed to read them.")),
                toggle("blurComments", trKey("Blur comments and reviews by default"),
                       trKey("Comments and reviews on detail pages stay blurred until you reveal them, even when they are not tagged as spoilers. This one switch covers Trakt and Letterboxd.")),
            ]),
        ], logo: Tracker.trakt.logo, dot: { $0.connected(.trakt) }),
        SettingsTab(id: "simkl", label: "Simkl", sections: [
            top(.simkl),
            SettingsSection(group: trKey("Tracking what you watch"), rows: [
                toggle("simklScrobbleEnabled", trKey("Scrobble to Simkl"), trKey("Automatically track what you are playing and save watch progress in real-time.")),
            ], shown: { $0.connected(.simkl) }),
            SettingsSection(title: trKey("Home Rail Settings"), subtitle: trKey("Choose which Simkl rails appear on your home screen."), rows: [
                toggle("simklHomeRailsEnabled", trKey("Show Simkl rails on Home"), trKey("Display your Watching, Plan to Watch, Up Next, and Trending rows on the home screen.")),
                toggle("simklUpNextRailEnabled", trKey("Show Up Next on Simkl rail"), trKey("Display upcoming episodes from your watching and plan-to-watch lists.")),
                toggle("simklTrendingRailEnabled", trKey("Show Simkl Trending Today rail"), trKey("Display today's trending movies, TV shows, and anime from Simkl.")),
            ], shown: { $0.connected(.simkl) }),
            SettingsSection(view: .note(trKey("Simkl rails are turned off, so none of the rows below appear on Home yet.")), shown: { $0.connected(.simkl) && !$0.flag("simklHomeRailsEnabled") }),
            SettingsSection(group: trKey("Movies"), rows: [rail("movies", "plantowatch", trKey("Plan to Watch"), trKey("Show a row of the movies on your Simkl plan-to-watch list."))],
                            shown: { $0.connected(.simkl) }),
            SettingsSection(group: trKey("TV Shows"), rows: [
                rail("shows", "watching", trKey("Watching"), trKey("Show a row of the shows you are part way through.")),
                rail("shows", "plantowatch", trKey("Plan to Watch"), trKey("Show a row of the shows on your Simkl plan-to-watch list.")),
            ], shown: { $0.connected(.simkl) }),
            SettingsSection(group: trKey("Anime"), rows: [
                rail("anime", "watching", trKey("Watching"), trKey("Show a row of the anime you are part way through.")),
                rail("anime", "plantowatch", trKey("Plan to Watch"), trKey("Show a row of the anime on your Simkl plan-to-watch list.")),
            ], shown: { $0.connected(.simkl) }),
        ], logo: Tracker.simkl.logo, dot: { $0.connected(.simkl) }),
        SettingsTab(id: "anilist", label: "AniList", sections: [
            top(.aniList),
            progress(.aniList, "anilistAutoSync", trKey("Sync watch progress with AniList"),
                     trKey("Finishing an anime episode updates your AniList progress. Forward only: it never lowers a count you already have."),
                     "anilistCountRewatches", trKey("Count AniList rewatches")),
            indicator(.aniList, "anilistSyncIndicator"),
            SettingsSection(title: trKey("Comments"), rows: [
                toggle("showAnilistComments", trKey("Show AniList comments"), trKey("Show forum threads and comments from AniList on anime detail pages.")),
                toggle("anilistBlurComments", trKey("Blur comments by default"),
                       trKey("Comments on anime pages are blurred until you reveal them, even if they are not tagged as spoilers."), shown: { $0.flag("showAnilistComments") }),
            ]),
        ], logo: Tracker.aniList.logo, dot: { $0.connected(.aniList) }),
        SettingsTab(id: "mal", label: "MyAnimeList", sections: [
            top(.mal),
            progress(.mal, "malAutoSync", trKey("Sync watch progress with MyAnimeList"),
                     trKey("Finishing an anime episode updates your MyAnimeList progress. Forward only: it never lowers a count you already have."),
                     "malCountRewatches", trKey("Count MyAnimeList rewatches")),
            indicator(.mal, "malSyncIndicator"),
        ], logo: Tracker.mal.logo, dot: { $0.connected(.mal) }, shown: { $0.offers(.mal) }),
        SettingsTab(id: "letterboxd", label: "Letterboxd", sections: [
            SettingsSection(rows: [toggle("letterboxd.on", trKey("Enable Letterboxd integration")), toggle("letterboxd.name", trKey("Letterboxd username")), toggle("letterboxd.add", trKey("Custom lists")),
                                   toggle("letterboxd.ratings", trKey("Show my rating on movie posters")), toggle("blurComments", trKey("Blur comments and reviews by default"))], view: .letterboxd),
        ], logo: "services/letterboxd.png", dot: { $0.extras.sites.letterboxdOn }),
        SettingsTab(id: "publicmetadb", label: "PublicMetaDB", sections: [
            SettingsSection(rows: [toggle("tracker.publicmetadb", "PublicMetaDB"), toggle("publicmetadbScrobbleEnabled", trKey("Scrobble playback progress"))],
                            view: .made { AnyView(PublicMetaTab(model: $0)) }),
        ], logo: "services/publicmetadb.svg", dot: { $0.extras.sites.publicMetaState.connected }),
    ]

    private static func top(_ t: Tracker) -> SettingsSection {
        SettingsSection(rows: [toggle("tracker.\(t.name)", t.label)], view: .made { AnyView(TrackerPart(model: $0, tracker: t)) })
    }

    /// The second needs the first.
    private static func progress(_ t: Tracker, _ sync: String, _ syncs: String, _ desc: String, _ again: String, _ counts: String) -> SettingsSection {
        SettingsSection(group: trKey("Tracking what you watch"), rows: [
            toggle(sync, syncs, desc),
            SettingsRow(id: again, label: counts, desc: trKey("Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress."),
                        says: { $0.flag(sync) ? nil : tr("Turn on Sync watch progress first.") }, rests: { !$0.flag(sync) }),
        ], shown: { $0.connected(t) })
    }

    private static func indicator(_ t: Tracker, _ field: String) -> SettingsSection {
        SettingsSection(title: trKey("Sync indicator"), subtitle: trKey("The badge that appears over the player when an episode syncs to your tracker."), rows: [
            toggle(field, trKey("Show sync indicator"), trKey("Turn off to hide the sync badge during playback.")),
            menu("syncIndicatorPosition", trKey("Sync badge position"), trKey("Corners keep it clear of subtitles along the bottom."), [
                ("top-left", trKey("Top left")), ("top-right", trKey("Top right")), ("bottom-left", trKey("Bottom left")), ("bottom-right", trKey("Bottom right")), ("bottom-center", trKey("Bottom center")),
            ], shown: { $0.flag(field) }),
        ], shown: { $0.connected(t) })
    }

    /// One of Simkl's lists on Home, kept inside one setting (`simklGranularFilters`).
    private static func rail(_ kind: String, _ list: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: "simkl.\(kind).\(list)", label: label, desc: desc,
                    get: { .bool($0.setting("simklGranularFilters")?[kind]?[list]?.looseBool ?? true) },
                    set: { model, on in
                        var all = model.setting("simklGranularFilters")?.object ?? [:], one = all[kind]?.object ?? [:]
                        one[list] = on
                        all[kind] = .object(one)
                        model.change("simklGranularFilters", .object(all))
                    })
    }

    /// Simkl's settings as they are before it is connected; what goes with it when it is taken away.
    static let simklUsual: [String: JSON?] = [
        "useSimklAvatar": false, "simklScrobbleEnabled": true, "simklEnableUserRatings": true, "simklHomeRailsEnabled": false,
        "simklUpNextRailEnabled": false, "simklTrendingRailEnabled": false, "showSimklBadge": true,
        "simklGranularFilters": ["movies": ["plantowatch": true], "shows": ["watching": true, "plantowatch": true], "anime": ["watching": true, "plantowatch": true]],
    ]
}

struct PublicMetaTab: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            SettingLines { PublicMetaLine(model: model) }
            if model.extras.sites.publicMetaState.connected { PublicMetaLines(model: model).transition(.opacity) }
        }
        .animation(Motion.quick, value: model.extras.sites.publicMetaState.connected)
        .task(id: model.active?.syncId) { await model.readConnections() }
    }
}
