import HarborKit
import SwiftUI

/// In the seek bar's place for a channel (live-controls.tsx): the last minutes where the stream
/// keeps them, else how far the programme is.
struct LiveBar: View {
    let model: PlayerModel
    let seat: LiveSeat

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle().fill(seat.behind == nil ? Theme.danger : .white.opacity(0.4)).frame(width: 8, height: 8)
                Text(tr("Live")).font(.system(size: 12, weight: .bold)).textCase(.uppercase)
            }
            .fixedSize()
            if let d = model.state.duration, d > 30 { LiveSeekBar(model: model, length: d) } else if let p = seat.programme { programme(p) } else { Spacer(minLength: 0) }
            if let s = seat.behind {
                Button { seat.toEdge() } label: {
                    HStack(spacing: 5) {
                        Text(tr("Go to live"))
                        Text(verbatim: s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s").foregroundStyle(.white.opacity(0.6)).monospacedDigit()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12).frame(height: 30).background(.white.opacity(0.14), in: .capsule).contentShape(Capsule())
                }
                .buttonStyle(.plain).help(tr("Jump to live edge"))
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: seat.behind == nil)
    }

    private func programme(_ p: Programme) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: LiveWords.clock(p.startMs))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(.white).frame(width: g.size.width * p.progress(seat.live.now))
                }
            }
            .frame(height: 5)
            .animation(.linear(duration: 1), value: seat.live.now)
            Text(verbatim: LiveWords.clock(p.endMs))
        }
        .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.85))
        .accessibilityElement(children: .combine)
    }
}

/// The last five minutes; now is at the right end.
private struct LiveSeekBar: View {
    let model: PlayerModel
    let length: Double
    private static let window = 300.0, edge = 12.0
    @State private var hover: CGFloat?
    @State private var scrub: CGFloat?
    @Environment(\.barsShown) private var barsShown
    @State private var shownFilm = LastShown<(at: Double, read: Double)>()

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let film = shownFilm(barsShown) { (at: model.at, read: model.at + model.state.bufferedAhead) }
            let back = scrub.map { (1 - Double($0)) * Self.window } ?? max(0, length - film.at - Self.edge)
            let at = CGFloat(min(max(1 - back / Self.window, 0), 1)), look = model.extras.seekLook, h = look.height(hovered: hover != nil, dragged: scrub != nil)
            // What is read is all there is of a channel, but for the edge it is kept behind.
            let read = 1 - max(0, length - film.read - Self.edge) / Self.window
            SeekTrack(look: look, played: at, ahead: CGFloat(min(max(read, Double(at)), 1)), hovered: hover != nil, dragged: scrub != nil) { _, _ in EmptyView() }
            .animation(nil, value: at)
            .frame(height: h)
            .overlay(alignment: .bottomLeading) {
                if let x = scrub ?? hover {
                    Text(verbatim: Self.words((1 - Double(x)) * Self.window)).font(Typeface.small.weight(.medium)).monospacedDigit()
                        .padding(.horizontal, 10).padding(.vertical, 5).darkGlass(in: .rect(cornerRadius: 9)).fixedSize()
                        .frame(width: 0).offset(x: min(max(w * x, 40), w - 40), y: -h - 10).allowsHitTesting(false).transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { p in if case .active(let p) = p { hover = min(max(p.x / w, 0), 1) } else { hover = nil } }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { scrub = min(max($0.location.x / w, 0), 1); model.activity() }
                .onEnded { v in
                    let x = Double(min(max(v.location.x / w, 0), 1))
                    model.go(to: max(0, length - max(2, (1 - x) * Self.window)))
                    scrub = nil
                })
            .animation(Motion.quick, value: h)
        }
        .frame(height: 24)
    }

    static func words(_ back: Double) -> String {
        if back < 5 { return tr("Live") }
        let s = Int(back)
        if s < 60 { return tr("{s}s ago", ["s": s]) }
        return s % 60 > 0 ? tr("{m}m {s}s ago", ["m": s / 60, "s": s % 60]) : tr("{m}m ago", ["m": s / 60])
    }
}

/// What a channel has besides: its star, the one before it, the guide.
struct LiveButtons: View {
    let model: PlayerModel
    let seat: LiveSeat

    var body: some View {
        let kept = seat.live.isFavorite(seat.channel)
        HStack(spacing: 4) {
            button(kept ? "star.fill" : "star", kept ? tr("Remove from favorites") : tr("Add to favorites")) { seat.live.toggleFavorite(seat.channel) }
            if seat.hasPrevious { button("arrow.uturn.backward", key(tr("Previous channel"), .previousChannel)) { seat.previous() } }
            if seat.canRecord { RecordButton(seat: seat, label: key(tr("Record"), .record)) }
            button("list.bullet.rectangle", key(tr("TV guide"), .guide)) { seat.show() }
        }
    }

    private func key(_ words: String, _ a: PlayerAction) -> String {
        let k = Keymap.display(model.hotkeys.binding(a))
        return k.isEmpty ? words : "\(words)  \(k)"
    }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 18, weight: .medium)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(BarButton()).help(label).accessibilityLabel(label)
    }
}

/// The guide over the picture (live-channel-overlay), and what stands there when a channel is gone.
struct LiveLayer: View {
    let app: AppModel
    let model: PlayerModel
    let seat: LiveSeat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if seat.dead { LiveGone(model: model, seat: seat).transition(.opacity) }
            if seat.recording { RecordSheet(seat: seat, recorder: seat.recorder).environment(\.overPlayer, true).transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.96))) }
            if seat.open {
                LiveOverlay(app: app, seat: seat, live: seat.live, browse: seat.browse)
                    .environment(\.overPlayer, true)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: seat.open)
        .animation(Motion.quick, value: seat.dead)
        .animation(Motion.quick, value: seat.recording)
    }
}

private struct LiveGone: View {
    let model: PlayerModel
    let seat: LiveSeat

    var body: some View {
        ZStack {
            Color.black.contentShape(Rectangle()).onTapGesture {}
            VStack(spacing: 14) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.inkSubtle).padding(.bottom, 4)
                Text(tr("This channel isn't responding")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: seat.channel.name).font(Typeface.lead).foregroundStyle(Theme.inkMuted)
                Text(tr("It looks offline right now. Free playlists often include channels that have gone dark, so another one is usually a click away."))
                    .font(Typeface.body).foregroundStyle(Theme.inkSubtle).multilineTextAlignment(.center).frame(maxWidth: 440)
                HStack(spacing: 10) {
                    Button(tr("Back")) { model.close() }.buttonStyle(PillButton(large: true))
                    Button(tr("Try again")) { seat.retry() }.buttonStyle(PillButton(large: true))
                    Button(tr("Browse channels")) { seat.show() }.buttonStyle(PillButton(on: true, large: true))
                }
                .padding(.top, 8)
            }
        }
    }
}

private struct LiveOverlay: View {
    let app: AppModel
    let seat: LiveSeat
    let live: LiveModel
    @Bindable var browse: LiveBrowse
    @State private var nav = CardNav()
    @State private var width: CGFloat = 1200
    @State private var details: ChannelLook?
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            head
            HStack(spacing: 10) {
                if live.channelSources.count > 1 { sources }
                PageSearchField(prompt: prompt, text: $browse.query, focus: $searching).frame(maxWidth: 340)
                    .onSubmit { searching = false }
                    .onExitCommand { if browse.query.isEmpty { searching = false } else { browse.query = "" } }
                Spacer(minLength: 0)
                PillPicker([(LiveBrowse.Mode.guide, tr("TV guide")), (.grid, tr("List"))], value: $browse.mode).help(tr("Toggle guide layout"))
            }
            .padding(.horizontal, Theme.pageInset)
            LiveGridView(model: app, live: live, browse: browse, nav: nav, width: width, active: details == nil && !searching, focused: $focused,
                         playing: seat.channel.id, escape: { seat.close() }, details: { details = ChannelLook(channel: $0, slot: $1) })
                .frame(maxHeight: .infinity)
        }
        .padding(.top, 34)
        .background {
            LinearGradient(colors: [.black.opacity(0.84), Color(hex: 0x101012, alpha: 0.97)], startPoint: .top, endPoint: .center)
                .contentShape(Rectangle()).onTapGesture {}
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(item: $details) { d in ChannelDetails(live: live, channel: d.channel, slot: d.slot) { details = nil }.panelHost() }
        .task {
            // A channel started while its playlist was not the one shown: the list comes in now.
            if live.lineup == nil, !live.known { await live.readSources() }
        }
    }

    private var prompt: String {
        if browse.pick == .favorites { return tr(live.favorites.count == 1 ? "Search {n} favorite" : "Search {n} favorites", ["n": live.favorites.count.formatted()]) }
        return live.lineup.map { tr("Search {n} channels", ["n": $0.channels.count.formatted()]) } ?? tr("Search channels")
    }

    private var head: some View {
        let ch = seat.channel, p = seat.programme, left = p.flatMap { LiveWords.left($0.endMs, live.now) }
        return HStack(alignment: .top, spacing: 16) {
            ChannelLogo(channel: ch, width: 76, height: 48).padding(10).background(.white.opacity(0.07), in: .rect(cornerRadius: Theme.cardRadius))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    LiveBadge()
                    Text(verbatim: ch.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                }
                Text(verbatim: p.map { [$0.title, "\(LiveWords.clock($0.startMs)) – \(LiveWords.clock($0.endMs))", left].compactMap(\.self).joined(separator: " · ") } ?? tr("No program info available"))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(1)
                if let words = p?.description { Text(verbatim: words).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
            }
            Spacer(minLength: 20)
            Button { seat.close() } label: { Label(tr("Close"), systemImage: "xmark").labelStyle(.titleAndIcon) }
                .buttonStyle(PillButton(large: true)).help(tr("Close guide"))
        }
        .padding(.horizontal, Theme.pageInset)
        .accessibilityElement(children: .contain)
    }

    private var sources: some View {
        PanelMenu {
            ForEach(live.channelSources) { s in
                PanelChoice(s.name, on: s.id == live.activeId) { live.select(s.id) }
            }
        } label: {
            HStack(spacing: 7) {
                Text(verbatim: live.active?.name ?? tr("No playlist")).lineLimit(1).frame(maxWidth: 220)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle)
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).frame(height: 34).background(Theme.fill, in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .help(tr("Browse provider"))
    }
}
