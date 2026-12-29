import HarborKit
import SwiftUI

/// Finding an event among what the viewer has: channels of the playlists, a stream kept for it, and the installed addons (watch-sources.tsx, addon-source-panel.tsx).
@MainActor
@Observable
final class WatchDesk {
    @ObservationIgnored let sports: SportsModel
    @ObservationIgnored private(set) var game: SportsGame
    private(set) var channels = SportsChannels()
    private(set) var matches: [ChannelMatch] = []
    private(set) var checking = true
    var picked: String?

    private(set) var found = SportsAddonSearch.Found()
    private(set) var searching = false
    private(set) var listing: SportsAddons.Listing?
    private(set) var streams: SportsAddons.Streams?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var opening: Task<Void, Never>?

    init(_ sports: SportsModel, _ game: SportsGame) { self.sports = sports; self.game = game }

    private var app: AppModel { sports.app }
    private var installed: [JSON] { (app.browse?.descriptors ?? []).map(JSON.object) }
    /// Esports aren't on channels of a playlist: only addons are asked.
    var usesChannels: Bool { sports.data.group(ofTag: game.league) != "esports" }
    var attached: Set<String> { Set(sports.sources.channels[game.league] ?? []) }
    var stream: SportsSources.Stream? { sports.sources.streams[game.eventId] }
    var selected: ChannelMatch? { matches.first { $0.id == picked } ?? matches.first { $0.tier == .exact || $0.attached } }
    var sources: [PlaylistSource] { sports.tuner.sources }
    var matching: [SportsAddons.Listing] { found.rows.filter { $0.match != nil } }
    private(set) var hasCatalogs = false

    func run() async {
        async let a: Void = findChannels()
        findListings()
        await a
    }
    func stop() { asking?.cancel(); opening?.cancel() }

    private func findChannels() async {
        guard usesChannels else { return checking = false }
        let c = await sports.tuner.channels()
        channels = c
        await match()
    }

    func match() async {
        let m = await sports.tuner.matches(game, channels, attached: attached)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { matches = m; checking = false }
    }

    func findListings() {
        asking?.cancel()
        let addons = installed
        searching = true; found = .init()
        asking = Task {
            for await f in sports.addons.find(addons, game, sport: sports.data.group(ofTag: game.league)) {
                guard !Task.isCancelled else { return }
                withAnimation(Motion.quick) { found = f; hasCatalogs = hasCatalogs || !f.rows.isEmpty || f.failed > 0; searching = !f.done }
            }
        }
    }

    func choose(_ l: SportsAddons.Listing?) {
        opening?.cancel()
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { listing = l; streams = nil }
        guard let l else { return }
        opening = Task {
            let s = await sports.addons.streams(l, installed: installed)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { streams = s }
        }
    }

    // MARK: Playing

    private var label: String { game.away.name.isEmpty ? (game.context?.name).flatMap { $0.isEmpty ? nil : $0 } ?? game.home.name : "\(game.away.name) v \(game.home.name)" }

    /// False when there is nothing to play yet.
    func play() -> Bool {
        if let s = stream {
            let title = s.title.isEmpty ? URL(string: s.url)?.host() ?? label : s.title
            start(LiveModel.source(s.url, title: label, from: title, headers: s.headers), id: "sports:\(game.id)", name: label, art: s.poster)
            return true
        }
        guard let ch = selected?.channel, let live = app.extras.live else { return false }
        live.play(ch, docked: true)
        return true
    }

    private func start(_ source: ParsedStream, id: String, name: String, art: String?) {
        let t = TitleRef(id: id, type: "tv", name: name, poster: art, background: art, logo: nil, description: SportsWords.league(game), releaseInfo: tr("Live"))
        app.start(PlaybackRequest(title: t, meta: nil, videoId: id, source: source, startMs: nil), docked: true)
    }

    func play(_ s: AddonStream, of l: SportsAddons.Listing) {
        let web = { (u: String?) in u?.wholeMatch(of: /(?i)https?:\/\/.+/) != nil }
        let type = l.meta["type"]?.string ?? "tv", id = l.meta["id"]?.string ?? ""
        if s.url == nil, let out = s.externalUrl {
            if web(out), let u = URL(string: out) { NSWorkspace.shared.open(u) } else { app.say(tr("Could not start this stream. Choose another source."), "exclamationmark.triangle") }
            return
        }
        // Torrents and the like go through the app's own list, which asks what it has to; so does a film an addon calls by the event's name.
        if s.infoHash != nil || !web(s.url) || (["movie", "series"].contains(type.lowercased()) && l.match != .event) {
            return app.showSources(SourcesRequest(title: TitleRef(id: id, type: type, name: l.name, poster: l.poster), videoId: id))
        }
        start(StreamParser.parse(s), id: id, name: l.name, art: l.poster)
    }

    /// An esports match has no channels to match; without addons that list events there is nothing to choose from.
    var offers: Bool { usesChannels || searching || hasCatalogs }

    // MARK: What is kept for next time

    func toggle(_ ch: LiveChannel) { sports.attach { $0.toggle(ch.id, league: game.league) }; Task { await match() } }
    func keep(_ s: SportsSources.Stream?) { withAnimation(Motion.quick) { sports.attach { $0.set(s, game: game.eventId) } } }
    func pick(_ m: ChannelMatch) { withAnimation(Motion.quick) { picked = m.id; if stream != nil { sports.attach { $0.set(nil, game: game.eventId) } } } }
}

struct WatchPanel: View {
    let desk: WatchDesk
    let width: CGFloat
    @State private var listing = false
    @State private var browsing = false
    @State private var query = ""
    @State private var limit = 12
    @FocusState private var typing: Bool

    private var app: AppModel { desk.sports.app }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if desk.offers {
                VStack(alignment: .leading, spacing: 18) {
                    if desk.usesChannels { channels }
                    if desk.searching || desk.hasCatalogs { addons.transition(.opacity) }
                }
                .slab().transition(.opacity)
            }
        }
        .task { await desk.run() }
        .onDisappear { desk.stop() }
    }

    // MARK: Channels

    private var hint: String {
        if desk.checking { return tr("Checking your channels…") }
        if let s = desk.stream { return s.title.isEmpty ? URL(string: s.url)?.host() ?? "" : s.title }
        return desk.selected?.channel.name ?? (desk.matches.isEmpty ? tr("No matching channel is connected yet.") : tr("Possible channels found. Choose the correct broadcast."))
    }

    @ViewBuilder private var channels: some View {
        let ready = desk.stream != nil || desk.selected != nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                if let ch = desk.selected?.channel, desk.stream == nil { SportsMark([ch.art], size: 40) { Image(systemName: "tv").foregroundStyle(Theme.inkSubtle) } }
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Watch with your sources")).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    HStack(spacing: 7) {
                        if desk.checking { ProgressView().controlSize(.mini) }
                        Text(verbatim: hint).lineLimit(2)
                        if ready { Text(verbatim: "·"); Text(desk.stream != nil || desk.selected?.attached == true ? tr("Your saved source") : tr("Matched from your channels")).foregroundStyle(Theme.inkSubtle) }
                    }
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).contentTransition(.opacity)
                }
                Spacer(minLength: 0)
            }
            if desk.game.state == .pre, ready { Text(tr("Event has not started. This opens the channel’s current broadcast.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
            Flow(spacing: 10) {
                if ready {
                    pill(desk.game.state == .pre ? tr("Preview channel") : tr("Play stream"), "play.fill", "watch", main: true) { _ = desk.play() }
                } else if desk.sources.isEmpty, !desk.checking {
                    pill(tr("Set up sources"), "tv", "watch", main: true) { app.back(); app.place = .live }
                }
                if !desk.matches.isEmpty { pill("\(tr("Choose channel")) · \(desk.matches.count)", listing ? "chevron.up" : "chevron.down", "choose", main: !ready) { withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { listing.toggle() } } }
                if !desk.sources.isEmpty { pill(tr("Configure sources"), "slider.horizontal.3", "configure") { app.desk.ask { close in ChannelPicks(desk: desk, close: close) } } }
                pill(desk.stream == nil ? tr("Paste a stream") : tr("Remove this stream"), desk.stream == nil ? "link" : "xmark", "paste") {
                    if desk.stream != nil { desk.keep(nil) } else { app.desk.ask { close in PasteStream(desk: desk, close: close) } }
                }
            }
            if listing {
                VStack(spacing: 2) {
                    ForEach(desk.matches) { m in
                        PickLine(id: "channel:\(m.id)", art: m.channel.art, symbol: "tv", title: m.channel.name, note: reason(m), on: desk.stream == nil && desk.selected?.id == m.id) { desk.pick(m) }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func reason(_ m: ChannelMatch) -> String {
        if m.attached { return tr("Your pick for this competition") }
        if m.reasons.contains(where: { $0.kind == .event }) { return tr("Event matchup found") }
        switch m.tier {
        case .exact: return tr("Strong match")
        case .likely: return tr("Likely match · check the broadcast")
        case .possible: return tr("Possible match · check the broadcast")
        }
    }

    private func pill(_ label: String, _ symbol: String, _ id: String, main: Bool = false, go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(label, systemImage: symbol).contentTransition(.symbolEffect(.replace)) }.buttonStyle(PillButton(on: main, large: true)).spot(id, radius: 22, press: go)
    }

    // MARK: Addons

    @ViewBuilder private var addons: some View {
        if desk.usesChannels { Rectangle().fill(Theme.fillWell).frame(height: 1) }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(tr("Addon sources")).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                let again = { desk.choose(nil); desk.findListings() }
                Button(action: again) { Image(systemName: "arrow.clockwise") }.buttonStyle(PillButton()).help(tr("Refresh")).accessibilityLabel(tr("Refresh")).disabled(desk.searching).spot("again", radius: 19, press: again)
            }
            if let l = desk.listing { chosen(l).transition(.opacity) } else { listings.transition(.opacity) }
        }
    }

    @ViewBuilder private var listings: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let rows = (browsing ? desk.found.rows : desk.matching).filter { q.isEmpty || "\($0.name) \($0.addonName)".lowercased().contains(q) }
        if desk.searching { EventNote(text: tr("Matching installed addons…"), busy: true) }
        else if desk.found.failed > 0 { Text(tr("Some addons did not respond. Try again.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
        if !desk.searching, desk.matching.isEmpty, !browsing { EventNote(text: tr("No matching addon listing yet.")) }
        if desk.found.rows.count > desk.matching.count || browsing {
            let turn = { withAnimation(Motion.quick) { browsing.toggle(); query = ""; limit = 12 } }
            Flow(spacing: 10) {
                Button(browsing ? tr("Matching events") : tr("Browse addon channels"), action: turn).buttonStyle(PillButton()).spot("browse", radius: 19, press: turn)
                if browsing { PageSearchField(prompt: tr("Search addon channels"), text: $query, focus: $typing).frame(width: min(280, width - 40)) }
            }
        }
        VStack(spacing: 2) {
            ForEach(rows.prefix(limit)) { l in
                PickLine(id: "addon:\(l.id)", art: l.poster, symbol: "puzzlepiece.extension", title: l.name, note: l.addonName, on: false, leads: true) { desk.choose(l) }
            }
        }
        if rows.count > limit {
            let more = { withAnimation(Motion.quick) { limit += 24 } }
            Button(tr("More addon channels"), action: more).buttonStyle(PillButton()).spot("more-addons", radius: 19, press: more)
        }
    }

    @ViewBuilder private func chosen(_ l: SportsAddons.Listing) -> some View {
        let back = { desk.choose(nil) }
        HStack(spacing: 12) {
            Button(action: back) { Label(tr("Back"), systemImage: "chevron.backward") }.buttonStyle(PillButton()).spot("addon-back", radius: 19, press: back)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: l.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: l.addonName).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
        }
        if let s = desk.streams {
            if s.streams.isEmpty { EventNote(text: s.failed ? tr("Could not load this addon’s streams.") : tr("No streams returned. The event may not be available yet.")) }
            VStack(spacing: 2) {
                ForEach(Array(s.streams.enumerated()), id: \.offset) { i, x in
                    let what = (x.title ?? x.description ?? "").replacing("\n", with: " · ")
                    PickLine(id: "stream:\(i)", art: nil, symbol: x.url == nil && (x.externalUrl != nil || x.ytId != nil) ? "arrow.up.forward.square" : "play.fill", title: (x.name ?? x.addonName).replacing("\n", with: " "),
                             note: "\(x.addonName) · \(what.isEmpty ? tr("Play stream") : what)", on: false) { desk.play(x, of: l) }
                }
            }
        } else { EventNote(text: tr("Checking addon streams…"), busy: true) }
    }
}

/// A line to press: a mark, two lines of words, a tick.
struct PickLine: View {
    let id: String
    let art: String?
    let symbol: String
    let title: String
    let note: String
    let on: Bool
    var leads = false
    let press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: 12) {
                SportsMark([art], size: 30) { Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.inkMuted) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink)
                    if !note.isEmpty { Text(verbatim: note).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink).transition(.opacity) }
                if leads { Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkSubtle) }
            }
            .padding(.horizontal, 10).frame(minHeight: 48)
            .background(on ? Theme.fill : over ? Theme.fillWell : .clear, in: .rect(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
        .accessibilityAddTraits(on ? .isSelected : [])
        .spot(id, radius: 10, press: press)
    }
}

/// Which channels are asked first for a competition.
private struct ChannelPicks: View {
    let desk: WatchDesk
    let close: () -> Void
    @State private var query = ""
    @FocusState private var typing: Bool

    var body: some View {
        let rows = desk.channels.search(query, limit: 60), kept = desk.attached
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Always use for {league}", ["league": SportsWords.league(desk.game)])).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            PageSearchField(prompt: tr("Search your channels"), text: $query, focus: $typing)
            if rows.isEmpty { EventNote(text: desk.checking ? tr("Checking your channels…") : tr("No sports channels found in your playlists."), busy: desk.checking) }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(rows, id: \.channel.id) { p in
                        PickLine(id: "pick:\(p.channel.id)", art: p.channel.art, symbol: "tv", title: p.channel.name, note: p.channel.group ?? "", on: kept.contains(p.channel.id)) { withAnimation(Motion.quick) { desk.toggle(p.channel) } }
                    }
                }
            }
            .frame(height: 340)
            HStack { Spacer(); Button(tr("Done"), action: close).buttonStyle(SettingButtonStyle(main: true)).keyboardShortcut(.defaultAction) }
        }
        .frame(width: 460)
        .onAppear { typing = true }
    }
}

/// The address of a stream itself, for this one event (add-stream-dialog.tsx). Pages aren't looked through for one.
private struct PasteStream: View {
    let desk: WatchDesk
    let close: () -> Void
    @State private var address = ""
    @State private var wrong = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Paste a stream")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            Text(verbatim: "\(SportsWords.title(desk.game))").font(Typeface.body).foregroundStyle(Theme.inkMuted)
            TextField("https://", text: $address).textFieldStyle(.plain).fieldSide().tint(Theme.ink).font(.system(size: 13)).padding(.horizontal, 11).frame(height: 34).background(.white.opacity(0.1), in: .rect(cornerRadius: 9)).focused($typing).onSubmit(save).onChange(of: address) { wrong = false }
            Text(tr("The address of the stream itself: HLS, DASH or a video file.")).font(Typeface.small).foregroundStyle(wrong ? Theme.danger : Theme.inkSubtle)
            HStack(spacing: 10) {
                Spacer()
                Button(tr("Cancel"), action: close).buttonStyle(SettingButtonStyle()).keyboardShortcut(.cancelAction)
                Button(tr("Save"), action: save).buttonStyle(SettingButtonStyle(main: true)).keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 440)
        .onAppear { typing = true }
    }

    private func save() {
        guard let s = SportsSources.Stream(address: address) else { return withAnimation(Motion.quick) { wrong = true } }
        desk.keep(s)
        close()
    }
}
