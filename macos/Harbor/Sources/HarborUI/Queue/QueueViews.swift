import HarborKit
import SwiftUI

extension AppModel {
    /// The pages the queue is on: its button in the corner, and its lines in the cards' menus (use-queue-surface.ts).
    var queueBelongs: Bool {
        switch pages.last?.page {
        case nil: [.home, .discover, .movies, .shows, .anime, .catalogs].contains(place)
        case .title?, .episode?: true
        default: false
        }
    }
}

/// In the window's corner while something is queued; the panel grows out of it (queue-basket.tsx).
struct QueuePill: View {
    let model: AppModel
    @State private var over = false

    private var here: Bool { model.active != nil && !model.center.isOpen && model.desk.dialog == nil && model.queueBelongs }

    var body: some View {
        let s = model.extras.lineup.state, shown = here && !s.items.isEmpty
        ZStack {
            if shown {
                Button { model.extras.lineup.open() } label: {
                    HStack(spacing: 11) {
                        ZStack {
                            if let p = s.upNext?.poster { RemoteImage(p, width: 26, height: 38).id(p).transition(.opacity) } else { Image(systemName: "text.line.first.and.arrowtriangle.forward").font(.system(size: 14)) }
                        }
                        .frame(width: 26, height: 38).clipShape(.rect(cornerRadius: 5))
                        Text(tr("Queue")).font(.system(size: 13, weight: .semibold))
                        Text(verbatim: "\(s.items.count)").font(.system(size: 12, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                            .padding(.horizontal, 7).frame(minWidth: 24, minHeight: 22).background(Theme.fill, in: .capsule)
                    }
                    .foregroundStyle(Theme.ink).padding(.leading, 8).padding(.trailing, 13).frame(height: 52).contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                .help(tr("Your queue"))
                .accessibilityLabel("\(tr("Your queue")) · \(tr("{count} in queue", ["count": s.items.count]))")
                .transition(.opacity.combined(with: .offset(y: 12)))
            }
        }
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: shown)
    }
}

/// The queue, what was finished from it, and the shows that add to it.
struct QueuePanel: View {
    let model: AppModel
    let close: () -> Void
    @State private var lit: String?
    @State private var height: CGFloat = 0
    @State private var clearing = false
    @FocusState private var focused: Bool

    private var desk: QueueDesk { model.extras.lineup }
    private var state: WatchQueue.State { desk.state }
    private var hasMore: Bool { !state.history.isEmpty || !state.shows.isEmpty }
    private var ids: [String] {
        switch desk.list {
        case .queue: state.items.map(\.id)
        case .history: state.history.map(\.id)
        case .shows: state.shows.map(\.id)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            head
            if hasMore || desk.list != .queue {
                PillPicker([(QueueDesk.List.queue, tr("Queue")), (.history, tr("Finished")), (.shows, tr("Shows"))], value: Binding(get: { desk.list }, set: turn))
            }
            if ids.isEmpty { empty } else { rows }
            foot
        }
        .frame(minWidth: 0, maxWidth: 456)
        .focusable().focusEffectDisabled().focused($focused)
        .task { for wait in [0, 60, 200] { try? await Task.sleep(for: .milliseconds(wait)); focused = true } }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            let by = press.key == .upArrow ? -1 : 1
            if press.modifiers.contains(.option) { if let lit, desk.list == .queue { desk.change { $0.step(lit, by) } } } else { move(by) }
            return .handled
        }
        .onSideKeys { by in
            guard hasMore else { return .ignored }
            let all = [QueueDesk.List.queue, .history, .shows]
            if let i = all.firstIndex(of: desk.list), all.indices.contains(i + by) { turn(all[i + by]) }
            return .handled
        }
        .onKeyPress(.return) { if clearing { clear() } else if let lit { press(lit) } else if desk.list == .queue { go() }; return .handled }
        .onDeleteKey { if let lit { remove(lit) }; return .handled }
        // The last one taken out by hand leaves nothing to show.
        .onChange(of: state.items.isEmpty) { _, none in if none, desk.list == .queue, !hasMore { close() } }
    }

    private func turn(_ l: QueueDesk.List) { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { desk.list = l; lit = nil; clearing = false } }

    private func move(_ by: Int) {
        guard !ids.isEmpty else { return }
        lit = ids[min(max((lit.flatMap(ids.firstIndex) ?? (by > 0 ? -1 : ids.count)) + by, 0), ids.count - 1)]
    }

    private func press(_ id: String) {
        switch desk.list {
        case .queue: if let item = state.items.first(where: { $0.id == id }) { close(); desk.start(item) }
        case .history: if let f = state.history.first(where: { $0.id == id }) { close(); desk.play(f.item) }
        case .shows: if let s = state.shows.first(where: { $0.id == id }) { close(); model.open(TitleRef(s.item)) }
        }
    }

    private func remove(_ id: String) {
        let next = ids.firstIndex(of: id).flatMap { i in ids.indices.contains(i + 1) ? ids[i + 1] : i > 0 ? ids[i - 1] : nil }
        switch desk.list {
        case .queue: desk.change { $0.remove(id) }
        case .shows: desk.change { $0.removeShow(id) }
        case .history: return
        }
        if lit == id { lit = next }
    }

    private func go() { close(); desk.start() }
    private func clear() {
        clearing = false
        desk.change { if desk.list == .history { $0.clearHistory() } else { $0.clear() } }
    }

    // MARK: Parts

    private var head: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Your queue")).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("{count} in queue", ["count": state.items.count])).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            if desk.list != .shows, !ids.isEmpty, !clearing {
                Button(tr("Clear")) { withAnimation(Motion.quick) { clearing = true } }.buttonStyle(PillButton()).transition(.opacity)
            }
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 30, height: 30).background(Theme.fillWell, in: .circle).contentShape(Circle())
            }
            .buttonStyle(.plain).accessibilityLabel(tr("Close"))
        }
    }

    private var empty: some View {
        let words = switch desk.list {
        case .queue: tr("Your queue is empty.")
        case .history: tr("What you finish from the queue is listed here.")
        case .shows: tr("Right-click a show and choose Add new episodes to queue.")
        }
        return Text(words).font(Typeface.body).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 44)
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 4) {
                    switch desk.list {
                    case .queue:
                        ForEach(state.items) { item in
                            row(item.id, item, over: item.id == state.upNext?.id ? tr("Up next") : nil, note: line(item), takes: tr("Remove from queue"))
                                .draggable(item.id)
                                .dropDestination(for: String.self) { dropped, _ in
                                    guard let id = dropped.first, desk.has(id) else { return false }
                                    desk.change { $0.move(id, before: item.id) }
                                    return true
                                }
                        }
                    case .history:
                        ForEach(state.history) { f in row(f.id, f.item, note: [line(f.item), tr("Finished {date}", ["date": day(f.at)])].compactMap { $0 }.joined(separator: " · "), takes: nil) }
                    case .shows:
                        Text(tr("New episodes of these shows are added while Harbor is open. Removing a show keeps the episodes already in your queue."))
                            .font(Typeface.small).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.bottom, 6)
                        ForEach(state.shows) { s in row(s.id, s.item, note: nil, takes: tr("Remove"), plays: false) }
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            }
            .frame(height: min(max(height, 60), 440))
            .onChange(of: lit) { _, l in if let l { withAnimation(Motion.quick) { proxy.scrollTo(l) } } }
        }
        .padding(.horizontal, -12)
        .id(desk.list)
        .transition(.opacity)
    }

    private func line(_ i: WatchQueue.Item) -> String? { i.video.map { "\(tr("S{s} E{e}", ["s": $0.season, "e": $0.episode])) · \($0.label)" } }
    private func day(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(.dateTime.day().month().year().locale(Locale(identifier: Words.current.language))) }

    private func row(_ id: String, _ item: WatchQueue.Item, over: String? = nil, note: String?, takes: String?, plays: Bool = true) -> some View {
        QueueLine(item: item, over: over, note: note, lit: lit == id, plays: plays, takes: takes, press: { press(id) }, remove: { remove(id) })
            .onHover { inside in if inside { lit = id } else if lit == id { lit = nil } }
            .id(id)
            .transition(.opacity)
    }

    @ViewBuilder private var foot: some View {
        ZStack {
            if clearing {
                HStack(spacing: 10) {
                    Text(desk.list == .history ? tr("Clear this list?") : tr("Clear your queue?")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    Button(tr("Cancel")) { withAnimation(Motion.quick) { clearing = false } }.buttonStyle(PillButton(large: true))
                    Button(tr("Clear")) { withAnimation(Motion.quick) { clear() } }.buttonStyle(PillButton(on: true, large: true))
                }
                .frame(height: 44)
                .transition(.opacity)
            } else if desk.list == .queue, !state.items.isEmpty {
                Button(action: go) {
                    Label(state.resumeItem != nil ? tr("Continue your queue") : tr("Start your queue"), systemImage: "play.fill")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 44).background(.white, in: .rect(cornerRadius: 12)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
    }
}

private struct QueueLine: View {
    let item: WatchQueue.Item
    let over: String?
    let note: String?
    let lit: Bool
    let plays: Bool
    let takes: String?
    let press: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: press) {
                HStack(spacing: 14) {
                    ZStack {
                        if plays {
                            RemoteImage(item.video?.thumbnail ?? item.background ?? item.poster, width: 106, height: 60)
                            Rectangle().fill(.black.opacity(lit ? 0.42 : 0))
                            Image(systemName: "play.fill").font(.system(size: 17)).foregroundStyle(.white).opacity(lit ? 1 : 0)
                        } else { RemoteImage(item.poster, width: 40, height: 60) }
                    }
                    .frame(width: plays ? 106 : 40, height: 60).background(Theme.elevated).clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        if let over { Text(over).font(Typeface.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted) }
                        Text(item.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                        if let note { Text(note).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(plays ? tr("Play {name}", ["name": item.name]) : item.name)
            if let takes {
                Button(action: remove) { Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Theme.inkMuted).frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain).opacity(lit ? 1 : 0).help(takes).accessibilityLabel("\(takes): \(item.name)")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.opacity(lit ? 1 : 0)))
        .animation(Motion.quick, value: lit)
    }
}

/// First in Continue Watching while the queue was begun: goes on where it was left (queue-continue-card.tsx).
struct QueueCard: View {
    let state: WatchQueue.State
    let width: CGFloat
    let lit: Bool
    let clear: () -> Void
    @Environment(\.cardLook) private var look

    private var posters: [String] {
        guard let now = state.resumeItem, let i = state.items.firstIndex(of: now) else { return [] }
        var seen = Set<String>()
        return Array(state.items[i...].compactMap(\.poster).filter { seen.insert($0).inserted }.prefix(4))
    }

    var body: some View {
        let height = width * 9 / 16, all = posters, each = width / CGFloat(max(all.count, 1))
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                HStack(spacing: 0) {
                    ForEach(all, id: \.self) { p in RemoteImage(p, width: each, height: height).frame(width: each, height: height).clipped() }
                }
                if all.isEmpty { Image(systemName: "text.line.first.and.arrowtriangle.forward").font(.system(size: 34)).foregroundStyle(Theme.inkMuted) }
                LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                Image(systemName: "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(lit ? .black : .white)
                    .frame(width: 42, height: 42).background(lit ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.55)), in: .circle)
            }
            .frame(width: width, height: height)
            .background(Theme.elevated)
            .overlay(alignment: .topTrailing) {
                if lit {
                    Button(action: clear) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 26, height: 26).background(.black.opacity(0.6), in: .circle).contentShape(Circle())
                    }
                    .buttonStyle(.plain).help(tr("Clear your queue")).accessibilityLabel(tr("Clear your queue")).padding(8).transition(.opacity)
                }
            }
            .animation(Motion.quick, value: lit)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Continue your queue?")).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink)
                Text(caption).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
            .belowLift(lit, width: width, height: height)
        }
    }

    private var caption: String {
        guard let i = state.resumeItem else { return "" }
        return i.video.map { "\(i.name) · \(tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]))" } ?? i.name
    }
}

/// A card's or an episode's way into the queue.
struct QueueMenuItems: View {
    let model: AppModel
    let title: TitleRef
    var video: Video?

    var body: some View {
        let desk = model.extras.lineup, there = desk.has(video?.id ?? title.id)
        Button(there ? tr("In your queue") : tr("Add to queue"), systemImage: there ? "checkmark" : "text.badge.plus") {
            if let video { desk.add(title, video) } else { desk.add(title) }
        }
        .disabled(there)
        if !title.isMovie, video == nil {
            Toggle(tr("Add new episodes to queue"), isOn: Binding(get: { desk.follows(title) }, set: { _ in desk.toggleShow(title) }))
        }
        // With something queued, the pill is on the page already.
        if video == nil, desk.state.items.isEmpty, !desk.state.shows.isEmpty || !desk.state.history.isEmpty {
            Button(tr("Open your queue"), systemImage: "list.bullet") { desk.open(desk.state.shows.isEmpty ? .history : .shows) }
        }
    }
}
