import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// Where the keys or the pointer are in the guide: a channel, or one of its programmes.
@MainActor
@Observable
final class GuideCursor {
    struct Spot: Hashable { var row: Int; var slot: GuideSlot? }
    private(set) var spot: Spot?
    /// The time the keys keep to while they go from channel to channel.
    @ObservationIgnored var anchor: Int?
    /// Counts the keys' moves, for the page to follow; the pointer's don't move it.
    private(set) var turn = 0
    @ObservationIgnored private var lastKey = Date.distantPast

    func point(_ s: Spot?) {
        // The grid sliding under a still pointer isn't a hover.
        guard Date().timeIntervalSince(lastKey) > 0.8, s != spot else { return }
        spot = s
    }
    func leave(_ s: Spot) { if spot == s { point(nil) } }
    func key(_ s: Spot?) { lastKey = Date(); spot = s; turn += 1 }
}

/// The programme the pointer rests on, for a look at its channel.
@MainActor
@Observable
final class GuideGlance {
    struct Rest: Equatable { var spot: GuideCursor.Spot; var channel: LiveChannel; var title: String }
    private(set) var rest: Rest?

    func rest(on r: Rest) { if r != rest { rest = r } }
    func leave(_ s: GuideCursor.Spot? = nil) { if rest != nil, s == nil || rest?.spot == s { rest = nil } }
}

/// The keys the guide answers to. The page around it holds the keyboard for it and the groups alike.
@MainActor
final class GuideHands {
    enum Key { case side(Int), down(Int), page(Int), press, details, now }
    var take: (Key) -> Bool = { _ in false }
}

/// The time grid: channels down, two days across (guide-view.tsx). Only what is in sight exists.
struct LiveGuideView: View {
    static let perMinute: CGFloat = 8, row: CGFloat = 76, ruler: CGFloat = 40
    /// How wide the channels stand, as it was last dragged.
    static let columns: ClosedRange<CGFloat> = 140...560, usual: CGFloat = 220
    private static let half = 30 * 60_000, span = 48 * 3_600_000, history = 12 * 3_600_000

    let model: AppModel
    let live: LiveModel
    let browse: LiveBrowse
    let channels: [LiveChannel]
    let hands: GuideHands
    /// The channel that plays, in the guide over the picture.
    var playing: String?
    /// Left of the channels, there are the groups.
    var leave: (() -> Void)?
    let play: (LiveChannel, GuideSlot?) -> Void
    var details: (LiveChannel, GuideSlot?) -> Void
    @State private var cursor = GuideCursor()
    @State private var glance = GuideGlance()
    @State private var from = 0
    @State private var sight = Sight()
    @State private var at = Offset()
    @State private var size: CGSize = .zero
    @State private var position = ScrollPosition()
    @State private var placed = false
    @State private var matching: LiveChannel?
    @State private var look = ProgrammeLook()
    @State private var dragged: CGFloat?
    @State private var pulled: CGFloat?
    @State private var overEdge = false

    /// Never more than leaves room for the programmes.
    private var column: CGFloat {
        let kept = dragged ?? live.shelf.choice("guideColumn").flatMap(Double.init).map { CGFloat($0) } ?? Self.usual
        return min(max(kept, Self.columns.lowerBound), min(Self.columns.upperBound, max(Self.usual, size.width * 0.6)))
    }

    /// What is in sight, in rows and half hours: coarse, so a scroll redraws only when either changes.
    private struct Sight: Equatable { var rows = 0..<12; var halves = 0..<12 }

    /// Where it is scrolled to, which nothing is drawn from.
    private final class Offset { var point = CGPoint.zero }

    private static func x(_ ms: Int, _ from: Int) -> CGFloat { CGFloat(ms - from) / 60_000 * perMinute }
    private var width: CGFloat { Self.x(Self.span, 0) }

    var body: some View {
        let _ = hands.take = { take($0) }
        VStack(spacing: 0) {
            GuideStrip(live: live, channels: channels, cursor: cursor, playing: playing, roomy: size.width > 620)
            if !live.hasGuide || (live.guide == nil && !live.guideLoading) {
                Text(live.hasGuide ? tr("Guide unavailable. Check the EPG source or refresh the playlist.") : tr("No guide source for this playlist. Add an EPG URL to see program listings."))
                    .font(Typeface.small).foregroundStyle(Theme.inkSubtle).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.bottom, 10).transition(.opacity)
            }
            if from > 0 { grid.overlay(alignment: .topLeading) { edge }.overlay { card } }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0; place() }
        .onAppear {
            from = (live.now - Self.history) / Self.half * Self.half
            place()
        }
        .onDisappear { if let id = live.activeId, playing == nil { live.guidePlaces[id] = .init(time: from + Int(at.point.x / Self.perMinute * 60_000), row: Int(at.point.y / Self.row)) } }
        .onChange(of: channels.first?.id) { cursor.key(nil); if placed { scroll(x: nil, y: 0) } }
        .onChange(of: cursor.turn) { follow() }
        .onChange(of: cursor.spot) { _, spot in
            look.rest(spot?.slot == nil || size.width < 620 ? nil : spot, spot?.slot.flatMap { live.guide?.guide.programme($0) }, tmdb: model.browse?.browsing.tmdb) { spot.flatMap(place(of:)) }
        }
        .sheet(item: $matching) { ch in GuideMatchSheet(live: live, channel: ch) { matching = nil }.panelHost() }
        // Time runs from the left in every language here, and the arrow keys with it.
        .environment(\.layoutDirection, .leftToRight)
        .overlay(alignment: .bottomTrailing) { if playing == nil { GuideCorner(live: live, glance: glance).padding(24) } }
    }

    // MARK: The grid

    private var grid: some View {
        let rows = sight.rows.clamped(to: 0..<channels.count), guide = live.guide, now = live.now
        let start = from + max(0, sight.halves.lowerBound - 1) * Self.half, end = from + (sight.halves.upperBound + 1) * Self.half
        return ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: column + width, height: Self.ruler + CGFloat(channels.count) * Self.row + 24)
                ForEach(rows, id: \.self) { r in
                    let ch = channels[r], slots = guide?.slots(ch) ?? []
                    ZStack(alignment: .topLeading) {
                        ForEach(slots.filter { $0.endMs > start && $0.startMs < end }) { s in
                            let a = max(0, Self.x(s.startMs, from)), b = min(width, Self.x(s.endMs, from))
                            GuideBlock(live: live, cursor: cursor, glance: playing == nil ? glance : nil, spot: .init(row: r, slot: s), channel: ch, now: now, width: max(b - a - 4, 6), column: column) { press(ch, s) }
                                .offset(x: a)
                        }
                        if slots.isEmpty {
                            // One field across the row: what is on is not known, the channel plays all the same.
                            Button { press(ch, nil) } label: {
                                Text(tr("No program info")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.horizontal, 14)
                                    .pinned(leading: column)
                                    .frame(width: width, height: Self.row - 6, alignment: .leading)
                                    .background(Theme.fillWell.opacity(0.5), in: .rect(cornerRadius: 10)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(height: Self.row - 6, alignment: .topLeading)
                    .offset(x: column, y: Self.ruler + CGFloat(r) * Self.row)
                }
                Rectangle().fill(Theme.danger).frame(width: 2, height: CGFloat(max(rows.count, 1)) * Self.row)
                    .offset(x: column + Self.x(now, from), y: Self.ruler + CGFloat(rows.lowerBound) * Self.row).allowsHitTesting(false)
                ZStack(alignment: .topLeading) {
                    // Hides what has gone under it.
                    ground.frame(width: column, height: CGFloat(rows.count) * Self.row)
                    ForEach(rows, id: \.self) { r in
                        GuideChannelCell(live: live, cursor: cursor, row: r, channel: channels[r], playing: channels[r].id == playing, width: column, match: live.guide == nil ? nil : { matching = channels[r] }) { press(channels[r], nil) }
                            .panelMenu {
                                ChannelMenu(live: live, browse: browse, channel: channels[r]) { details(channels[r], nil) }
                                if live.guide != nil { Button(tr("Match EPG"), systemImage: "link") { matching = channels[r] } }
                            }
                            .offset(y: CGFloat(r - rows.lowerBound) * Self.row)
                    }
                }
                .offset(y: Self.ruler + CGFloat(rows.lowerBound) * Self.row)
                .pinnedAcross()
                rulerView.offset(x: column).pinnedDown()
                ground.frame(width: column, height: Self.ruler).overlay(alignment: .leading) { corner }.pinnedAcross().pinnedDown()
            }
        }
        .scrollPosition($position)
        .scrollIndicators(.automatic, axes: .vertical)
        .onScrollGeometryChange(for: Sight.self) { g in
            let x = max(0, g.contentOffset.x), y = max(0, g.contentOffset.y), half = 30 * Self.perMinute
            let r = Int(y / Self.row), h = Int(x / half)
            return Sight(rows: max(0, r - 1)..<max(1, Int(((y + g.containerSize.height) / Self.row).rounded(.up)) + 1),
                         halves: max(0, h)..<max(1, Int(((x + g.containerSize.width - column) / half).rounded(.up))))
        } action: { sight = $1 }
        .onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { at.point = $1; look.hide() }
        .background(MiddleDrag { d in position.scrollTo(point: CGPoint(x: max(0, at.point.x - d.width), y: max(0, at.point.y - d.height))) })
        .defaultScrollAnchor(.topLeading, for: .alignment)
        .opacity(placed ? 1 : 0)
        .clipped()
    }

    /// Where the channels end, to be dragged wider or narrower (guide-view.tsx).
    private var edge: some View {
        Rectangle().fill(.white.opacity(overEdge || dragged != nil ? 0.35 : 0)).frame(width: 2)
            .frame(width: 10).frame(maxHeight: .infinity).contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .onHover { overEdge = $0 }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { dragged = min(max((dragged ?? column) + $0.translation.width - (pulled ?? 0), Self.columns.lowerBound), Self.columns.upperBound); pulled = $0.translation.width }
                .onEnded { _ in live.shelf.choose("guideColumn", "\(Int(column))"); pulled = nil })
            .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation(Motion.quick) { dragged = Self.usual }; live.shelf.choose("guideColumn", nil) })
            .animation(Motion.quick, value: overEdge)
            .help(tr("Drag to resize the channel column"))
            .accessibilityLabel(tr("Drag to resize the channel column"))
            .offset(x: column - 9)
    }

    /// The part of a programme that is in sight, in the grid's own measures.
    private func place(of s: GuideCursor.Spot) -> CGRect? {
        guard let slot = s.slot else { return nil }
        let a = max(column + Self.x(slot.startMs, from) - at.point.x, column), b = min(column + Self.x(slot.endMs, from) - at.point.x, size.width)
        let y = Self.ruler + CGFloat(s.row) * Self.row - max(0, at.point.y)
        return b > a && y > -Self.row && y < size.height ? CGRect(x: a, y: y, width: b - a, height: Self.row - 6) : nil
    }

    /// What the programme is, under it or over it, whichever has the room.
    private var card: some View {
        GeometryReader { g in
            if let s = look.shown {
                let under = s.place.midY < g.size.height / 2, room = under ? g.size.height - s.place.maxY : s.place.minY
                let x = min(max(s.place.minX + 8, 8), max(8, g.size.width - ProgrammeCard.width - 14))
                ProgrammeCard(shown: s, now: live.now, room: room)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: under ? .topLeading : .bottomLeading)
                    .padding(under ? .top : .bottom, under ? s.place.maxY + 8 : g.size.height - s.place.minY + 8)
                    .offset(x: x)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: under ? .top : .bottom)))
                    .id(s.spot)
            }
        }
        .allowsHitTesting(false)
    }

    private var ground: Color { playing == nil ? Theme.canvas : Color(hex: 0x101012) }

    @ViewBuilder private var corner: some View {
        let here = from + sight.halves.lowerBound * Self.half
        HStack(spacing: 8) {
            Text(Self.day(here, now: live.now)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            let x = Self.x(live.now, from) / (30 * Self.perMinute)
            if Int(x) < sight.halves.lowerBound || Int(x) >= sight.halves.upperBound {
                Button(tr("Now"), action: toNow).buttonStyle(PillButton()).help(tr("Jump to now")).transition(.opacity)
            }
        }
        .padding(.leading, 14)
        .animation(Motion.quick, value: sight.halves)
    }

    private var rulerView: some View {
        let first = sight.halves.lowerBound, last = min(sight.halves.upperBound + 1, Self.span / Self.half)
        return ZStack(alignment: .topLeading) {
            ground.frame(width: width, height: Self.ruler)
            ForEach(first..<max(first + 1, last), id: \.self) { h in
                let ms = from + h * Self.half
                HStack(spacing: 6) {
                    if h == 0 || Calendar.current.component(.day, from: Self.date(ms)) != Calendar.current.component(.day, from: Self.date(ms - 1)) {
                        Text(Self.day(ms, now: live.now)).fontWeight(.semibold).foregroundStyle(Theme.ink)
                    }
                    Text(verbatim: LiveWords.clock(ms)).monospacedDigit()
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                .frame(height: Self.ruler)
                .offset(x: Self.x(ms, from))
            }
        }
    }

    private static func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
    static func day(_ ms: Int, now: Int) -> String {
        let c = Calendar.current, d = date(ms)
        if c.isDateInToday(d) { return tr("Today") }
        if c.isDateInTomorrow(d) { return tr("Tomorrow") }
        if c.isDateInYesterday(d) { return tr("Yesterday") }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    // MARK: Moving

    /// Where it was left, or now with a little of what was before; over the picture, at the channel that plays.
    private func place() {
        guard !placed, from > 0, size.width > 0 else { return }
        var x = nowEdge, y: CGFloat = 0
        if let playing, let r = channels.firstIndex(where: { $0.id == playing }) {
            y = max(0, CGFloat(r) * Self.row - Self.row * 1.5)
            cursor.key(.init(row: r, slot: live.guide.flatMap { GuideMatch.at($0.slots(channels[r]), live.now).current }))
        } else if let id = live.activeId, let was = live.guidePlaces[id] {
            y = CGFloat(was.row) * Self.row
            if was.time > from, was.time < from + Self.span, abs(was.time - live.now) < 6 * 3_600_000 { x = Self.x(was.time, from) }
        }
        at.point = CGPoint(x: x, y: y)
        position.scrollTo(point: at.point)
        DispatchQueue.main.async { withAnimation(Motion.quick) { placed = true } }
    }

    /// The half hour that has now in it, or the one before when it has only begun: its time stands whole at the edge.
    /// With little room, what is on now comes first instead.
    private var nowEdge: CGFloat {
        let edge = size.width - column < 460 ? live.now - 8 * 60_000 : (live.now - 10 * 60_000) / Self.half * Self.half
        return max(0, Self.x(edge, from) - 8)
    }

    private func toNow() { scroll(x: nowEdge, y: nil) }

    private func scroll(x: CGFloat?, y: CGFloat?) {
        // Both at once: given one alone, a view that scrolls both ways starts the other from nothing.
        withAnimation(Motion.quick) { position.scrollTo(point: CGPoint(x: max(0, x ?? at.point.x), y: max(0, y ?? at.point.y))) }
    }

    private func slots(_ r: Int) -> [GuideSlot] { live.guide?.slots(channels[r]) ?? [] }

    private func take(_ key: GuideHands.Key) -> Bool {
        switch key {
        case .side(let n): side(n)
        case .down(let n): down(n)
        case .page(let n): down(n * max(1, sight.rows.count - 3))
        case .now: toNow()
        case .press, .details:
            guard let s = cursor.spot, channels.indices.contains(s.row) else { return false }
            if case .press = key { press(channels[s.row], s.slot) } else { details(channels[s.row], s.slot) }
        }
        return true
    }

    private func side(_ step: Int) {
        guard let s = cursor.spot, channels.indices.contains(s.row) else { return down(1) }
        let all = slots(s.row).filter { $0.endMs > from && $0.startMs < from + Self.span }
        if let slot = s.slot, let i = all.firstIndex(of: slot) {
            if all.indices.contains(i + step) {
                cursor.anchor = max(all[i + step].startMs, from) + 60_000
                return cursor.key(.init(row: s.row, slot: all[i + step]))
            }
            if step < 0 { cursor.key(.init(row: s.row)) }
        } else if step > 0 {
            guard let first = all.first(where: { $0.endMs > (cursor.anchor ?? live.now) }) ?? all.last else { return }
            cursor.key(.init(row: s.row, slot: first))
        } else {
            cursor.key(nil)
            leave?()
        }
    }

    private func down(_ step: Int) {
        guard !channels.isEmpty else { return }
        guard let s = cursor.spot else {
            let r = min(channels.count - 1, max(0, sight.rows.lowerBound + (sight.rows.lowerBound == 0 ? 0 : 1)))
            return cursor.key(.init(row: r, slot: GuideMatch.at(slots(r), live.now).current))
        }
        let r = min(max(0, s.row + step), channels.count - 1)
        guard s.slot != nil else { return cursor.key(.init(row: r)) }
        let (on, next) = GuideMatch.at(slots(r), cursor.anchor ?? live.now)
        cursor.key(.init(row: r, slot: on ?? next))
    }

    /// Brings what the keys went to into sight.
    private func follow() {
        guard let s = cursor.spot, placed else { return }
        let top = CGFloat(sight.rows.lowerBound + (sight.rows.lowerBound == 0 ? 0 : 1)), seen = (size.height - Self.ruler) / Self.row - 1.5
        var x: CGFloat?, y: CGFloat?
        if CGFloat(s.row) < top + 0.5 { y = CGFloat(s.row) * Self.row - Self.row * 0.5 } else if CGFloat(s.row) > top + seen - 1.5 { y = (CGFloat(s.row) - seen + 2) * Self.row }
        if let slot = s.slot {
            let a = Self.x(max(slot.startMs, from), from), left = CGFloat(sight.halves.lowerBound) * 30 * Self.perMinute, page = size.width - column
            // Its title stays at the edge, so one that is well in sight needs no scrolling.
            if a < left, Self.x(slot.endMs, from) < left + 160 { x = a - 60 } else if a > left + page - 220 { x = a - page * 0.4 }
        }
        if x != nil || y != nil { scroll(x: x, y: y) }
    }

    private func press(_ ch: LiveChannel, _ s: GuideSlot?) {
        // Many providers allow one connection: the look ends before anything plays.
        glance.leave()
        look.hide()
        guard let s else { return play(ch, nil) }
        if s.startMs > live.now { return details(ch, s) }
        if s.endMs > live.now { return play(ch, nil) }
        // What is over plays again where the provider keeps it.
        if Catchup.url(ch, startMs: s.startMs, endMs: s.endMs, nowMs: live.now) != nil { play(ch, s) } else { details(ch, s) }
    }
}

private extension View {
    /// Keeps its place against the scrolling, sideways or down.
    func pinnedAcross() -> some View { visualEffect { c, p in c.offset(x: max(0, -p.frame(in: .scrollView(axis: .horizontal)).minX)) } }
    func pinnedDown() -> some View { visualEffect { c, p in c.offset(y: max(0, -p.frame(in: .scrollView(axis: .vertical)).minY)) } }
    /// Words stay in sight while the start of what they stand on has gone under the channels.
    func pinned(leading: CGFloat, room: CGFloat = .infinity) -> some View {
        visualEffect { c, p in c.offset(x: min(max(0, leading - p.frame(in: .scrollView(axis: .horizontal)).minX), room)) }
    }
}

/// The channel under the resting pointer, playing softly in the corner (guide-hover-preview.tsx).
private struct GuideCorner: View {
    let live: LiveModel
    let glance: GuideGlance
    @State private var preview = ChannelPreview(after: .seconds(2), volume: 22)
    @State private var front = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rest = front && !reduceMotion && live.app.playback == nil ? glance.rest : nil
        ZStack {
            if let p = preview.player, let rest {
                ZStack(alignment: .bottom) {
                    Color.black
                    PlayerVideoView(player: p).opacity(preview.playing ? 1 : 0)
                    if !preview.playing { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity) }
                    HStack(spacing: 8) {
                        LiveBadge()
                        Text(verbatim: rest.title.isEmpty ? rest.channel.name : rest.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.bottom, 9).padding(.top, 24)
                    .background(LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .bottom, endPoint: .top))
                }
                .frame(width: 288, height: 162)
                .clipShape(.rect(cornerRadius: 10))
                .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
                .transition(.scale(scale: 0.92, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .animation(Motion.close, value: preview.player == nil || rest == nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: rest) { _, r in preview.show(r?.channel) }
        .onDisappear { preview.close() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { n in
            if let w = n.object as? NSWindow, w === PlayerModel.window { front = w.occlusionState.contains(.visible) }
        }
    }
}

private struct GuideBlock: View {
    let live: LiveModel
    let cursor: GuideCursor
    let glance: GuideGlance?
    let spot: GuideCursor.Spot
    let channel: LiveChannel
    let now: Int
    let width: CGFloat
    let column: CGFloat
    let press: () -> Void

    var body: some View {
        let s = spot.slot!, on = s.startMs <= now && s.endMs > now, past = s.endMs <= now, lit = cursor.spot == spot
        let again = past && Catchup.url(channel, startMs: s.startMs, endMs: s.endMs, nowMs: now) != nil
        // Wide enough to say what it is about, and when it ends (guide-program-block.tsx).
        let wide = width > 190
        let about = wide ? live.guide?.guide.programme(s).description.flatMap { $0.isEmpty ? nil : $0 } : nil
        Button(action: press) {
            VStack(alignment: .leading, spacing: about == nil ? 4 : 2) {
                if width > 44 {
                    Text(verbatim: live.guide?.guide.title(s) ?? "").font(.system(size: 13, weight: .medium)).foregroundStyle(past && !again && !lit ? Theme.inkSubtle : Theme.ink)
                    if let about { Text(verbatim: about).font(Typeface.caption).foregroundStyle(past && !lit ? Theme.inkSubtle : Theme.inkMuted) }
                    HStack(spacing: 5) {
                        if again { Image(systemName: "arrow.counterclockwise").font(.system(size: 9, weight: .bold)) }
                        if wide {
                            if on { Text(tr("Live")).fontWeight(.bold).textCase(.uppercase).foregroundStyle(Theme.danger) }
                            Text(verbatim: (["\(LiveWords.clock(s.startMs)) – \(LiveWords.clock(s.endMs))", again ? tr("Replay") : on ? LiveWords.left(s.endMs, now) : past ? tr("Ended") : nil].compactMap { $0 }).joined(separator: " · "))
                        } else { Text(verbatim: again ? tr("Replay") : on ? LiveWords.left(s.endMs, now) ?? "" : LiveWords.clock(s.startMs)) }
                    }
                    .font(Typeface.caption).foregroundStyle(lit ? Theme.inkMuted : Theme.inkSubtle)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: about == nil ? nil : 420, alignment: .leading)
            .pinned(leading: column, room: max(0, width - (wide ? 170 : 90)))
            .frame(width: width, height: LiveGuideView.row - 6, alignment: .leading)
            .background(lit ? AnyShapeStyle(Color(hex: 0x3A3A3F)) : on ? AnyShapeStyle(Theme.raised) : AnyShapeStyle(Theme.surface))
            .overlay(alignment: .bottomLeading) { if on { Rectangle().fill(Theme.danger).frame(width: width * Double(now - s.startMs) / Double(max(1, s.endMs - s.startMs)), height: 2) } }
            .clipShape(.rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover {
            $0 ? cursor.point(spot) : cursor.leave(spot)
            $0 ? glance?.rest(on: .init(spot: spot, channel: channel, title: live.guide?.guide.title(s) ?? "")) : glance?.leave(spot)
        }
        .onDisappear { glance?.leave(spot) }
        .animation(Motion.quick, value: lit)
        .accessibilityValue(LiveWords.clock(s.startMs))
    }
}

private struct GuideChannelCell: View {
    let live: LiveModel
    let cursor: GuideCursor
    let row: Int
    let channel: LiveChannel
    let playing: Bool
    let width: CGFloat
    /// Picks another channel of the guide for it.
    let match: (() -> Void)?
    let press: () -> Void
    @State private var over = false

    var body: some View {
        let spot = GuideCursor.Spot(row: row), lit = cursor.spot == spot, near = cursor.spot?.row == row, kept = live.favoriteIds.contains(channel.id)
        Button(action: press) {
            HStack(spacing: 12) {
                if width > 190 { ChannelLogo(channel: channel, width: 52, height: 30) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: channel.name).font(.system(size: 13, weight: .medium)).foregroundStyle(near || playing ? Theme.ink : Theme.inkMuted).lineLimit(2)
                    if playing { Text(tr("Now playing")).font(Typeface.caption).foregroundStyle(Theme.danger) }
                    else if let n = channel.number { Text(verbatim: n).font(Typeface.caption).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                }
                Spacer(minLength: 0)
                if kept, !over { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.inkSubtle) }
            }
            .padding(.leading, 12).padding(.trailing, over ? match == nil ? 36 : 64 : 12)
            .frame(width: width - 12, height: LiveGuideView.row - 6)
            .background(lit ? Theme.fillHover : .clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if over {
                HStack(spacing: 0) {
                    small(kept ? "star.fill" : "star", kept ? tr("Remove from favorites") : tr("Add to favorites")) { live.toggleFavorite(channel) }
                    if let match { small("link", tr("Match EPG"), match) }
                }
                .padding(.trailing, 6)
                .transition(.opacity)
            }
        }
        .onHover { over = $0; $0 ? cursor.point(spot) : cursor.leave(spot) }
        .animation(Motion.quick, value: near)
        .animation(Motion.quick, value: over)
        .accessibilityLabel(tr("Play {name}", ["name": channel.name]))
    }

    private func small(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).contentTransition(.symbolEffect(.replace)).frame(width: 28, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

/// What the lit programme is about, over the grid.
private struct GuideStrip: View {
    let live: LiveModel
    let channels: [LiveChannel]
    let cursor: GuideCursor
    let playing: String?
    /// Wide enough for what the programme is about beside its name.
    let roomy: Bool

    var body: some View {
        let r = cursor.spot?.row ?? playing.flatMap { id in channels.firstIndex { $0.id == id } } ?? 0
        let ch = channels.indices.contains(r) ? channels[r] : nil
        let slot = cursor.spot?.slot ?? ch.flatMap { c in live.guide.flatMap { GuideMatch.at($0.slots(c), live.now).current } }
        let p = slot.flatMap { live.guide?.guide.programme($0) }
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: p?.title ?? ch?.name ?? "").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: [p == nil ? ch?.group : ch?.name, slot.map { "\(LiveWords.clock($0.startMs)) – \(LiveWords.clock($0.endMs))" }, p?.category].compactMap { $0 }.joined(separator: " · "))
                    .font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            .frame(maxWidth: roomy ? 330 : .infinity, alignment: .leading)
            if roomy { Text(verbatim: p?.description ?? "").font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(height: 54, alignment: .top)
        .padding(.horizontal, 14).padding(.bottom, 12)
        .accessibilityHidden(true)
    }
}

/// Another channel of the guide for one that found none, or the wrong one (epg-match-modal.tsx).
struct GuideMatchSheet: View {
    let live: LiveModel
    let channel: LiveChannel
    let close: () -> Void
    @State private var all: [(id: String, name: String)] = []
    @State private var query = ""
    @FocusState private var typing: Bool

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased(), now = live.guide?.guideId(channel)
        let shown = q.isEmpty ? all : all.filter { ArabicText.matches("\($0.name) \($0.id)", q) }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Match EPG channel")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Text(verbatim: channel.name).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            PageSearchField(prompt: tr("Search {n} EPG channels", ["n": all.count.formatted()]), text: $query, focus: $typing)
                .onSubmit { if !q.isEmpty, let g = shown.first { live.override(channel, with: g.id); close() } }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(shown, id: \.id) { g in
                        Button { live.override(channel, with: g.id); close() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: g.name).font(Typeface.body).foregroundStyle(Theme.ink)
                                    Text(verbatim: g.id).font(Typeface.caption).foregroundStyle(Theme.inkSubtle)
                                }
                                .lineLimit(1)
                                Spacer()
                                if g.id == now { Text(tr("Matched")).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                            }
                            .padding(.horizontal, 12).frame(height: 44)
                            .background(g.id == now ? Theme.fill : .clear, in: .rect(cornerRadius: Theme.controlRadius))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if shown.isEmpty { Text(tr("No EPG channels match. This playlist's EPG source may be empty.")).font(Typeface.body).foregroundStyle(Theme.inkSubtle).padding(.vertical, 30) }
                }
            }
            .frame(height: 340)
            HStack {
                if live.guide?.overrides[channel.id] != nil { Button(tr("Clear match")) { live.override(channel, with: nil); close() }.buttonStyle(PillButton(large: true)) }
                Spacer()
                Button(tr("Close"), action: close).buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.surface)
        .task {
            typing = true
            guard let g = live.guide?.guide else { return }
            all = await Task.detached { g.listed }.value
        }
    }
}
