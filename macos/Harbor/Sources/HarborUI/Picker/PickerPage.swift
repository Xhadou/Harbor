import HarborKit
import SwiftUI

/// Where a video's sources are found and picked. The List (stremio-layout.tsx): rows under menus, in one column.
/// The Table (play-picker/modern): what is about to play and the filters on one side, Harbor's pick and every
/// source in columns on the other. Condensed: one source in full. The arrows go from control to control, Return
/// presses, Escape goes back. While Play looks for itself, the film's picture stands here instead.
struct PickerPage: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var desk = SourceDesk()
    @State private var state = PickerState()
    @State private var meta: Meta?
    @State private var width: CGFloat = 0
    /// What is at home already: over the addons' sources, not ranked among them.
    @State private var held: [HeldCopy] = []
    /// Why the source pressed last can't be opened.
    @State private var trouble: String?
    @State private var stage: Stage
    @State private var turn = Turn()
    @FocusState private var focused: Bool

    private enum Stage {
        /// Something is to start by itself.
        case looking
        case list
        /// Nothing that could have started by itself, and nobody to ask for a source.
        case exhausted, noSource
    }

    /// One search. `again`: the addons are asked anew, for the viewer to pick.
    private struct Turn: Hashable { var n = 0, again = false }

    init(model: AppModel, request: SourcesRequest, active: Bool) {
        self.model = model; self.request = request; self.active = active
        _stage = State(initialValue: request.auto == nil ? .list : .looking)
    }

    private var layout: PickerLayout { model.pickerLayout(request) }
    private var condensed: Bool { layout == .card }
    private var listed: Bool { layout == .list }
    private var beside: Bool { layout == .table && width >= 1084 }
    private var room: CGFloat { width - (beside ? sideWidth + gap : 0) - 2 * Theme.pageInset }
    private var sideWidth: CGFloat { width >= 1200 ? 340 : 300 }
    /// Where the headings stop: under the way back, and near the window's edge where the title stands there instead.
    private var lid: CGFloat { beside ? 14 : 56 }
    private var spacing: CGFloat { listed ? 20 : 28 }
    private var gap: CGFloat { width >= 1400 ? 48 : width >= 1200 ? 36 : 28 }

    var body: some View {
        ZStack {
            switch stage {
            case .looking: LookingPage(request: filled, desk: desk, cancel: leave).transition(.opacity)
            case .list: page.transition(.opacity)
            case .exhausted:
                ExhaustedPage(title: filled.title, art: filled.art, episode: filled.episode.map { " " + tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) } ?? "",
                              tried: desk.found.playable.count, kid: model.active?.kid == true, browse: { show(.list) }, back: model.back).transition(.opacity)
            case .noSource: AddSourcePage(model: model, title: filled.title, art: filled.art, back: model.back).transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Theme.canvas)
        .task(id: turn) { await search() }
        .onChange(of: desk.found.raw) { change(asked: false) }
        .onChange(of: model.failedSources.keys) { change(asked: false) }
        .onChange(of: desk.gaveUp) { if desk.gaveUp { change(asked: true); show(.list) } }
        .onChange(of: model.findsNothing) { if stage == .noSource, !model.findsNothing { again(false) } }
        .task { if request.download || model.extras.party.joined { return }; let found = await model.held(request); withAnimation(Motion.quick) { held = found } }
        .onAppear { if layout == .table { state.sort = TableSort(model.setting("pickerModernSort")) } }
    }

    private func show(_ s: Stage) { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { stage = s } }

    /// The viewer picks after all: what there is by now, while the rest still comes.
    private func leave() { desk.leaveToViewer() }

    private func again(_ asked: Bool) {
        if !asked { show(request.auto == nil ? .list : .looking) }
        turn = Turn(n: turn.n + 1, again: asked)
    }

    private var page: some View {
        ScrollViewReader { proxy in
            HStack(alignment: .top, spacing: gap) {
                if beside {
                    ScrollView(.vertical) { side.padding(.top, 72).padding(.bottom, 48) }
                        .scrollIndicators(.never).frame(width: sideWidth)
                }
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        VStack(alignment: .leading, spacing: spacing) {
                            if listed { ListHeader(request: filled) } else if !beside { side }
                            atHome
                            if let trouble { TroubleNote(words: tr(PickTrouble.key(trouble))) { tell(nil) } }
                            if let host { HostSource(source: host).transition(.opacity) }
                            VStack(alignment: .leading, spacing: 0) {
                                if state.all.isEmpty, saved != nil || !held.isEmpty, desk.done {
                                    // What stands above is enough.
                                } else { notes }
                                VStack(alignment: .leading, spacing: spacing) {
                                    if !state.all.isEmpty {
                                        if !model.extras.debrids.desk.services.isEmpty { CachedTip(model: model) }
                                        ActiveFilterNote(model: model, fellBack: desk.found.fellBack, rank: rank)
                                    }
                                    if state.all.isEmpty { EmptyView() } else if listed {
                                        VStack(alignment: .leading, spacing: 12) {
                                            SourceAddonMenu(model: model, state: state, change: change)
                                            SourceMenus(model: model, state: state, change: change, rank: rank)
                                        }
                                        if state.rows.isEmpty { SourcesHidden(state: state, change: change) }
                                    } else if condensed {
                                        CondensedPicker(model: model, state: state, request: filled, host: host, tally: desk.done ? desk.found.tally : nil, width: min(room, Self.column), press: press, mode: mode, change: change)
                                    } else { PickerPick(model: model, state: state, press: press, mode: mode) }
                                }
                            }
                        }
                        .frame(maxWidth: listed ? Self.rows : condensed ? Self.column : .infinity, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 72 - lid).padding(.bottom, 22)
                        if listed {
                            PickerList(model: model, state: state, request: filled, host: host, press: press, change: change)
                                .frame(maxWidth: Self.rows).frame(maxWidth: .infinity)
                        }
                        if !state.all.isEmpty, layout == .table {
                            PickerTable(model: model, desk: desk, state: state, width: room,
                                        host: host, solid: !artwork, lid: lid, press: press, change: change)
                        }
                    }
                    .padding(.bottom, 80)
                }
                .safeAreaPadding(.top, lid)
                // A lifted row reaches over the List's edges.
                .scrollClipDisabled(listed)
            }
            .padding(.horizontal, Theme.pageInset)
            .onAppear {
                state.keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id, anchor: id.hasPrefix("row:") ? .center : id == "drawer" ? .top : nil) } }
            }
        }
        .background { if artwork { backdrop } }
        .overlay(alignment: .topLeading) { if besideBack { refreshButton.padding(.leading, Chrome.afterLights + Chrome.button + 8) } }
        .overlay(alignment: .topTrailing) { if !besideBack { refreshButton.padding(.trailing, max(model.language == "ar" ? Chrome.afterLights : Theme.pageInset, Chrome.shared.corner + 8)) } }
        .overlay(alignment: .bottom) {
            if listed, !state.all.isEmpty {
                VStack(spacing: 8) {
                    if state.changed { ChangedPill(change: change).transition(.opacity.combined(with: .offset(y: 8))) }
                    if !desk.done { WaitingPill(model: model, pending: desk.pending, logos: state.logos).transition(.opacity.combined(with: .offset(y: 8))) }
                }
                .padding(.bottom, 18)
                .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: state.changed)
            }
        }
        .holdsKeys($focused, when: active, model: model)
        .spotKeys(state.keys, start: "pick", back: model.back)
    }

    private static let column: CGFloat = 1080, rows: CGFloat = 900

    private var artwork: Bool { layout != .table || model.flag("pickerModernBackdrop") }
    private var besideBack: Bool { model.flag("pickerRefreshNextToBack") }

    /// The one on this Mac already.
    private var saved: DownloadItem? { request.download ? nil : model.extras.downloads.saved(title: request.title.id, video: request.videoId) }

    @ViewBuilder private var atHome: some View {
        if saved != nil || !held.isEmpty {
            let last = model.lastSource(request.title)?.url
            VStack(alignment: .leading, spacing: 10) {
                if let saved {
                    HomeRow(id: "saved", list: listed) { model.extras.downloads.play(saved) } line: { SavedLine(item: saved, lit: $0) }
                }
                ForEach(Array(held.enumerated()), id: \.element.id) { i, c in
                    if listed, i == 0 || held[i - 1].isLocal != c.isLocal {
                        Text(c.isLocal ? tr("On your disk") : tr("Home servers")).font(Typeface.small.weight(.medium)).foregroundStyle(Theme.inkMuted).padding(.top, i == 0 ? 0 : 12)
                    }
                    HomeRow(id: "held:\(c.id)", list: listed) { play(c) } line: { HeldLine(copy: c, state: model.servers.health(of: c), lit: $0, playedLast: c.id == last) }
                        .disabled(model.servers.health(of: c) == .inactive)
                        .panelMenu {
                            Button(tr("Play this version")) { play(c) }
                            if model.active?.kid != true {
                                switch c {
                                case .server: Button(tr("Manage home servers"), action: model.manageServers)
                                case .local(let f): Button(tr("Show in folder")) { model.showInFinder(f) }
                                }
                            }
                        }
                }
            }
            .task { await model.servers.watchHealth() }
            .transition(.opacity)
        }
    }

    private func play(_ c: HeldCopy) { Task { await model.play(c, for: filled, meta: meta, byHand: true) } }

    private var host: RoomSource? { request.download ? nil : model.extras.party.hostSource(for: request.title, video: request.videoId, roomId: request.roomId) }

    private var backdrop: some View {
        RemoteImage(filled.title.background ?? request.title.backdrop, width: 1600, height: 900)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .blur(radius: model.flag("streamBackdropBlur") ? listed ? 60 : 40 : 0)
            .opacity(listed ? 0.35 : 1)
            .clipped()
            .overlay { if listed { Theme.canvas.opacity(0.72) } else { LinearGradient(colors: [Theme.canvas.opacity(0.72), Theme.canvas.opacity(0.94)], startPoint: .top, endPoint: .bottom) } }
    }

    /// The request with what its details added.
    private var filled: SourcesRequest {
        guard let meta else { return request }
        var r = request
        r.episode = r.episode ?? meta.videos.first { $0.id == r.videoId }
        r.title.genres = r.title.genres.isEmpty ? meta.genres : r.title.genres
        r.title.background = r.title.background ?? meta.background
        r.title.logo = r.title.logo ?? meta.logo
        r.title.releaseInfo = r.title.releaseInfo ?? meta.releaseInfo
        return r
    }

    private var side: some View { PickerSide(model: model, request: filled, meta: meta, desk: desk, state: state, flat: !beside, bare: condensed, change: change) }

    private var refreshButton: some View {
        Button { again(true) } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).contentShape(Circle())
                .symbolEffect(.rotate, isActive: !desk.done && !model.reduceMotion)
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink).glassEffect(.regular.interactive(), in: .circle)
        .disabled(!desk.done).opacity(desk.done ? 1 : 0.6)
        .help(tr("Refresh"))
        .spot("refresh", on: desk.done, radius: 20) { again(true) }
        .padding(.top, besideBack ? 12 + Chrome.shared.bar : 12)
    }

    private var notes: some View {
        PickerNotes(model: model, desk: desk, state: state, request: filled, released: meta?.released, gap: spacing, recheck: { again(true) }) { safety in
            Task { await desk.loosen(safety); change(asked: true) }
        }
    }

    private func search() async {
        let again = turn.again
        if again { show(.list) }
        async let run: Void = desk.run(request, model: model, partial: again || request.auto == nil, again: again, auto: again ? nil : request.auto, host: { host })
        async let details = try? model.meta(request.title)
        if !again { let m = await details; withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { meta = m } } else { _ = await details }
        await run
        guard !Task.isCancelled else { return }
        if !again, active, saved == nil, held.isEmpty, desk.found.raw == 0, asksForSource { return show(.noSource) }
        if !again, active, let start = model.starting(desk.order, host: host) {
            model.play(start.pick, for: filled, meta: meta, others: start.others)
            model.dropSources()
            return
        }
        // It was to start, and the viewer has gone elsewhere: the list then, whole.
        if !desk.done { await desk.run(request, model: model, partial: true) }
        guard !Task.isCancelled else { return }
        defer { if stage == .looking { show(request.auto?.best == true && desk.order.isEmpty && host == nil && !desk.gaveUp ? .exhausted : .list) } }
        if !again, !request.download { model.extras.debrids.prepare(desk.found.playable, for: filled) }
        change(asked: false)
    }

    private func change(asked: Bool) {
        withAnimation(Motion.pick(asked ? Motion.quick : Motion.open, reduce: model.reduceMotion)) { state.refresh(desk, request: filled, model: model, asked: asked) }
    }

    private func mode(_ m: String) {
        model.change("streamMode", .string(m))
        Task { await desk.rankAgain(); change(asked: true) }
    }

    /// The saved filters were changed: the same answers, ranked anew.
    private func rank() { Task { await desk.rankAgain(); change(asked: true) } }

    /// A child can't add an addon: it gets the list and why it is empty.
    private var asksForSource: Bool { model.findsNothing && model.canOpenSettings }

    private func tell(_ code: String?) { if code != trouble { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { trouble = code } } }

    private func press(_ s: TableSource) {
        let code = s.opensPage ? nil : PickTrouble.code(s.source.parsed.stream, services: !model.pickDebrids.isEmpty, peers: TorrentRules(settings: model.settings).enabled)
        tell(code)
        if code != nil { return }
        // The List starts whatever is pressed; the others say first what a press does.
        if listed, !s.opensPage {
            if request.download { return model.download(s.source, for: filled) }
            model.failedSources.remove(s.source.parsed.stream)
            return model.asking(s.source.parsed) { model.play(s.source, for: filled, meta: meta) }
        }
        switch PickAction.of(s, model) {
        case .page: if let url = s.source.parsed.stream.externalUrl.flatMap(URL.init), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
        case .play:
            model.failedSources.remove(s.source.parsed.stream)
            model.asking(s.source.parsed) { model.play(s.source, for: filled, meta: meta) }
        case .cache: model.extras.debrids.queue(s.source.parsed)
        case .queued: break
        case .none: model.say(tr("Not cached"), "bolt.slash")
        }
    }
}

/// A copy at home, as a row over the addons' sources.
private struct HomeRow<Line: View>: View {
    let id: String
    /// As wide and as high as the List's own rows.
    let list: Bool
    let play: () -> Void
    @ViewBuilder let line: (Bool) -> Line
    @State private var over = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Color.clear.spot(id, on: enabled, press: play) { _, lit in
            line(lit || over).padding(list ? 18 : 16).background(Theme.raised.opacity(lit || over ? 1 : 0.7), in: .rect(cornerRadius: 16)).contentShape(Rectangle())
                .compositingGroup().lift(list && (lit || over), width: 900)
                .animation(.easeOut(duration: 0.15), value: lit || over)
        }
        .onTapGesture(perform: play).onHover { over = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

/// What is about to play: its picture, its name, how many sources, and the filters.
struct PickerSide: View {
    let model: AppModel
    let request: SourcesRequest
    let meta: Meta?
    let desk: SourceDesk
    let state: PickerState
    /// Over the list instead of beside it: low, so the list is in sight.
    let flat: Bool
    /// Only the words: Condensed has the picture with its pick.
    var bare = false
    let change: (Bool) -> Void
    @State private var open = false

    var body: some View {
        let still = model.mask(watched: false, next: true).still ? nil : request.episode?.thumbnail
        let wide = still ?? request.title.background ?? request.title.backdrop
        let layout = flat ? AnyLayout(HStackLayout(alignment: .center, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        VStack(alignment: .leading, spacing: 20) {
            layout {
                if let wide, !bare {
                    Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                        .overlay { RemoteImage(wide, width: 340, height: 192) }
                        .overlay { if request.title.logo != nil { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) } }
                        .overlay(alignment: .bottomLeading) {
                            if let logo = request.title.logo { RemoteImage(logo, width: 180, height: 60, contentMode: .fit).frame(maxWidth: flat ? 110 : 170, maxHeight: flat ? 34 : 54, alignment: .bottomLeading).padding(flat ? 10 : 14).opacity(0.85) }
                        }
                        .clipShape(.rect(cornerRadius: Theme.cardRadius))
                        .frame(maxWidth: flat ? CGFloat(240).fitted : 420)
                        .transition(.opacity)
                }
                VStack(alignment: .leading, spacing: 10) {
                    if !eyebrow.isEmpty { Text(eyebrow).font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted) }
                    Text(name).font(.system(size: flat ? 26 : 30, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(flat ? 2 : 3).fixedSize(horizontal: false, vertical: true)
                    Text(tally).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).monospacedDigit().fixedSize(horizontal: false, vertical: true).contentTransition(.numericText())
                    if let words = request.episode?.overview, !words.isEmpty, !model.mask(watched: false, next: true).words {
                        Text(words).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(3).lineLimit(open ? nil : flat ? 2 : 3).contentShape(Rectangle())
                            .onTapGesture { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { open.toggle() } }
                    }
                }
            }
            if !bare { PickerFilters(model: model, state: state, flat: flat, change: change) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var name: String {
        guard !request.title.isMovie, let v = request.episode else { return request.title.name }
        return v.label
    }

    private var eyebrow: String {
        guard !request.title.isMovie, let v = request.episode else { return [request.title.releaseInfo ?? "", request.title.genres.prefix(2).joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " · ") }
        return [request.title.name, tr("Season {n}", ["n": v.season]), tr("Episode {n}", ["n": v.episode])].joined(separator: " · ")
    }

    private var tally: String {
        let total = state.all.count
        let minutes = request.title.isMovie ? meta?.runtime.flatMap { Int($0.prefix { $0.isNumber }) } : nil
        var parts = minutes.map { $0 > 0 ? [tr("{n} min", ["n": $0])] : [] } ?? []
        if total > 0 {
            if state.matching == 0 { parts.append(total == 1 ? tr("No source matches these filters.") : tr("None of the {n} sources match these filters.", ["n": total])) } else {
                let sources = !state.filters.isEmpty ? tr("{shown} of {total} sources", ["shown": state.matching, "total": total])
                    : desk.done ? (total == 1 ? tr("{n} source", ["n": 1]) : tr("{n} sources", ["n": total]))
                    : (total == 1 ? tr("{n} source so far", ["n": 1]) : tr("{n} sources so far", ["n": total]))
                parts += [sources, tr("{ready} ready to start at once", ["ready": state.ready])]
            }
        }
        return parts.joined(separator: " · ")
    }
}
