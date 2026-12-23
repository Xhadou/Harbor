import HarborKit
import SwiftUI

/// The Table (play-picker/modern): what is about to play and the filters on one side, Harbor's pick and every
/// source in columns on the other. The arrows go from control to control, Return presses, Escape goes back.
struct PickerPage: View {
    let model: AppModel
    let request: SourcesRequest
    let active: Bool
    @State private var desk = SourceDesk()
    @State private var state = PickerState()
    @State private var meta: Meta?
    @State private var width: CGFloat = 0
    @State private var turn = 0
    @FocusState private var focused: Bool

    private var beside: Bool { width >= 1084 }
    private var sideWidth: CGFloat { width >= 1200 ? 340 : 300 }
    /// Where the headings stop: under the search field, and under the way back where the list lies there.
    private var lid: CGFloat { beside ? 50 : 94 }
    private var gap: CGFloat { width >= 1400 ? 48 : width >= 1200 ? 36 : 28 }

    var body: some View {
        ScrollViewReader { proxy in
            HStack(alignment: .top, spacing: gap) {
                if beside {
                    ScrollView(.vertical) { side.padding(.top, 104).padding(.bottom, 48) }
                        .scrollIndicators(.never).frame(width: sideWidth)
                }
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        VStack(alignment: .leading, spacing: 28) {
                            if !beside { side }
                            notes
                            if !state.all.isEmpty { PickerPick(model: model, state: state, press: press, mode: mode) }
                        }
                        .padding(.top, 104 - lid).padding(.bottom, 22)
                        if !state.all.isEmpty {
                            PickerTable(model: model, desk: desk, state: state, width: width - (beside ? sideWidth + gap : 0) - 2 * Theme.pageInset,
                                        host: host, solid: !artwork, lid: lid, press: press, change: change)
                        }
                    }
                    .padding(.bottom, 64)
                }
                .safeAreaPadding(.top, lid)
            }
            .padding(.horizontal, Theme.pageInset)
            .onAppear {
                state.keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id, anchor: id.hasPrefix("row:") ? .center : nil) } }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { if artwork { backdrop } }
        .background(Theme.canvas)
        .overlay(alignment: .topLeading) { BackButton(action: model.back) }
        .overlay(alignment: .topTrailing) { refreshButton }
        .holdsKeys($focused, when: active, model: model)
        .spotKeys(state.keys, start: "pick", back: model.back)
        .task(id: turn) { await search() }
        .onChange(of: desk.found.raw) { change(asked: false) }
        .onChange(of: model.failedSources.keys) { change(asked: false) }
        .onAppear { state.sort = TableSort(model.setting("pickerModernSort")) }
    }

    private var artwork: Bool { model.flag("pickerModernBackdrop") }
    private var host: RoomSource? { model.extras.party.hostSource(for: request.title, video: request.videoId, roomId: request.roomId) }

    private var backdrop: some View {
        RemoteImage(filled.title.background ?? request.title.backdrop, width: 1600, height: 900)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
            .overlay(LinearGradient(colors: [Theme.canvas.opacity(0.72), Theme.canvas.opacity(0.94)], startPoint: .top, endPoint: .bottom))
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

    private var side: some View { PickerSide(model: model, request: filled, meta: meta, desk: desk, state: state, flat: !beside, change: change) }

    private var refreshButton: some View {
        Button { turn += 1 } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).contentShape(Circle())
                .symbolEffect(.rotate, isActive: !desk.done && !model.reduceMotion)
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink).glassEffect(.regular.interactive(), in: .circle)
        .disabled(!desk.done).opacity(desk.done ? 1 : 0.6)
        .help(tr("Refresh"))
        .spot("refresh", on: desk.done, radius: 20) { turn += 1 }
        .padding(.trailing, Theme.pageInset).padding(.top, 52)
    }

    private var notes: some View {
        PickerNotes(model: model, desk: desk, request: filled, released: meta?.released, recheck: { turn += 1 }) { safety in
            Task { await desk.loosen(safety); change(asked: true) }
        }
    }

    private func search() async {
        let again = turn > 0
        async let run: Void = desk.run(request, model: model, partial: request.auto == nil)
        async let details = try? model.meta(request.title)
        if !again { let m = await details; withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { meta = m } } else { _ = await details }
        await run
        guard !Task.isCancelled else { return }
        let ready = model.starters(desk.found.playable)
        if !again, let auto = request.auto, active, let pick = model.pick(auto, from: ready, title: request.title, host: host) {
            model.play(pick, for: filled, meta: meta, others: ready.filter { $0 != pick && model.mayStart($0.parsed) })
            model.dropSources()
            return
        }
        change(asked: false)
    }

    private func change(asked: Bool) {
        withAnimation(Motion.pick(asked ? Motion.quick : Motion.open, reduce: model.reduceMotion)) { state.refresh(desk, request: filled, model: model, asked: asked) }
    }

    private func mode(_ m: String) {
        model.change("streamMode", .string(m))
        Task { await desk.rankAgain(); change(asked: true) }
    }

    private func press(_ s: TableSource) {
        switch PickAction.of(s, state, model) {
        case .page: if let url = s.source.parsed.stream.externalUrl.flatMap(URL.init), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
        case .play:
            model.failedSources.remove(s.source.parsed.stream)
            model.asking(s.source.parsed) { model.play(s.source, for: filled, meta: meta) }
        case .cache: fetch(s)
        case .queued: break
        case .none: model.say(tr("Not cached"), "bolt.slash")
        }
    }

    /// Tells TorBox to fetch a torrent it does not have yet.
    private func fetch(_ s: TableSource) {
        guard let torrent = TorrentSource(s.source.parsed.stream), let torbox = model.torbox, state.sending == nil else { return }
        withAnimation(Motion.quick) { state.sending = torrent.infoHash }
        Task {
            do {
                try await torbox.queue(torrent)
                withAnimation(Motion.quick) { _ = state.queued.insert(torrent.infoHash) }
            } catch let e as TorBoxDebrid.Failure { model.say(PickerWords.debrid(e), "exclamationmark.triangle") } catch {}
            withAnimation(Motion.quick) { state.sending = nil }
        }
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
    let change: (Bool) -> Void
    @State private var open = false

    var body: some View {
        let still = model.mask(watched: false, next: true).still ? nil : request.episode?.thumbnail
        let wide = still ?? request.title.background ?? request.title.backdrop
        let layout = flat ? AnyLayout(HStackLayout(alignment: .center, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        VStack(alignment: .leading, spacing: 20) {
            layout {
                if let wide {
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
            PickerFilters(model: model, state: state, flat: flat, change: change)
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
