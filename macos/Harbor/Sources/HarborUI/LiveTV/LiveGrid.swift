import HarborKit
import SwiftUI

/// Every channel of a playlist beside its groups. A playlist has tens of thousands: only the rows in
/// sight exist, each placed by its number, so the last is as near as the first.
struct LiveGridView: View {
    private static let row = "channels"
    let model: AppModel
    let live: LiveModel
    let browse: LiveBrowse
    let nav: CardNav
    let width: CGFloat
    let active: Bool
    var focused: FocusState<Bool>.Binding
    /// Over the picture: the channel that plays, and what Escape does.
    var playing: String?
    var escape: (() -> Void)?
    let details: (LiveChannel, GuideSlot?) -> Void
    @State private var inGroups = false
    @State private var position = ScrollPosition(edge: .top)
    @State private var hands = GuideHands()

    /// Too little room for the groups beside the channels: they are in a menu above them.
    private var narrow: Bool { width < 820 }

    var body: some View {
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            if narrow { GroupsMenu(live: live, browse: browse).padding(.horizontal, Theme.pageInset).padding(.bottom, browse.mode == .guide ? 16 : 6).transition(.opacity) } else {
                GroupsColumn(live: live, browse: browse, keys: inGroups)
                    .frame(width: GroupsColumn.width).transition(.opacity)
            }
            if browse.mode == .guide, !browse.shown.isEmpty {
                LiveGuideView(model: model, live: live, browse: browse, channels: browse.shown, hands: hands, playing: playing, leave: narrow ? nil : { inGroups = true }, play: { live.play($0, $1) }, details: details)
                    .padding(.leading, narrow ? Theme.pageInset - 14 : 6)
            } else { channels }
        }
        .modifier(GridKeys(guide: browse.mode == .guide && !inGroups && !browse.shown.isEmpty ? hands : nil, focused: focused, active: active, model: model, live: live, browse: browse, nav: nav, groups: !narrow, inGroups: $inGroups, escape: escape ?? browse.goBack, details: { details($0, nil) }))
        .animation(Motion.quick, value: narrow)
        .onChange(of: narrow) { inGroups = false }
        .onChange(of: browse.pick) { nav.set(nil); position.scrollTo(edge: .top) }
        .onChange(of: browse.query) { nav.set(nil); position.scrollTo(edge: .top) }
        .onChange(of: live.activeId) { inGroups = false; position.scrollTo(edge: .top) }
    }

    @ViewBuilder private var channels: some View {
        let fit = GridFit(width: narrow ? width - Theme.pageInset * 2 : width - GroupsColumn.width - Theme.pageInset - 24)
        if browse.shown.isEmpty {
            ScrollView {
                if live.active?.kind == .epg {
                    PageNote(symbol: "calendar.day.timeline.left", title: tr("EPG / XMLTV only"), text: tr("Stored as a standalone EPG source. No channels are loaded for EPG-only entries; they're kept here for future attachment to existing playlists."))
                } else if browse.pick == .favorites, browse.query.isEmpty {
                    PageNote(symbol: "star", title: tr("No favorites yet"), text: tr("Add a channel with its star, and it is here from every playlist."), action: (tr("All channels"), { browse.pick = .all }))
                } else {
                    PageNote(symbol: "tv", title: tr("No channels match"), text: tr("Try a different category or clear your filters."), action: (tr("Reset filters"), { browse.query = ""; browse.pick = .all }))
                }
            }
            .frame(maxWidth: .infinity)
            .transition(.opacity)
        } else {
            let networks = browse.pick == .all && browse.query.trimmingCharacters(in: .whitespaces).isEmpty ? live.topRows.filter { $0.channels.count > 2 } : []
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if !networks.isEmpty { NetworkRows(live: live, browse: browse, rows: networks, nav: nav) { details($0, nil) }.padding(.bottom, 18) }
                    let all = browse.shown, now = live.now, guide = live.guide
                    SightGrid(row: Self.row, count: all.count, columns: fit.columns, tall: fit.row(follows: guide != nil), nav: nav, position: $position, above: 14 + (networks.isEmpty ? 0 : NetworkRows.height(networks.count) + 18), id: { all[$0].id }) { i in
                        LiveCell(live: live, browse: browse, nav: nav, row: Self.row, channel: all[i], on: guide?.now(all[i], now), width: fit.cell) { details($0, nil) }
                    }
                }
                .padding(.leading, narrow ? Theme.pageInset : 12).padding(.trailing, Theme.pageInset).padding(.top, 14).padding(.bottom, 60)
            }
            .scrollPosition($position)
            .quiets(nav)
            .onAppear { lines(fit, networks) }
            .onChange(of: fit) { lines(fit, networks) }
            .onChange(of: networks.count) { lines(fit, networks) }
            .transition(.opacity)
        }
    }

    private func lines(_ fit: GridFit, _ networks: [LiveModel.TopRow]) {
        nav.lines = {
            networks.map { .init(row: "net-\($0.row.id)", items: $0.channels.map(\.channel.id)) }
                + [.init(row: Self.row, items: browse.shown.map(\.id), columns: fit.columns)]
        }
    }
}

/// The keys of the groups, the grid and the guide.
private struct GridKeys: ViewModifier {
    /// Set while they go to the guide.
    let guide: GuideHands?
    var focused: FocusState<Bool>.Binding
    let active: Bool
    let model: AppModel
    let live: LiveModel
    let browse: LiveBrowse
    let nav: CardNav
    /// There is a column of groups to go to.
    let groups: Bool
    @Binding var inGroups: Bool
    let escape: () -> Void
    let details: (LiveChannel) -> Void
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content
        .holdsKeys(focused, when: active && !model.center.isOpen, model: model)
        .onSideKeys { step in
            // Time runs from the left in every language.
            if let guide { _ = guide.take(.side(direction == .rightToLeft ? -step : step)); return .handled }
            if inGroups { if step > 0, !browse.shown.isEmpty { inGroups = false; if browse.mode != .guide, nav.focus == nil { nav.move(dx: 0, dy: 1) } }; return .handled }
            if !nav.move(dx: step, dy: 0) || nav.focus == nil, step < 0, groups { inGroups = true; nav.set(nil) }
            return .handled
        }
        .onKeyPress(.upArrow) { if let guide { _ = guide.take(.down(-1)) } else if inGroups { GroupsColumn.step(live, browse, -1) } else { nav.move(dx: 0, dy: -1) }; return .handled }
        .onKeyPress(.downArrow) { if let guide { _ = guide.take(.down(1)) } else if inGroups { GroupsColumn.step(live, browse, 1) } else { nav.move(dx: 0, dy: 1) }; return .handled }
        .onKeyPress(.pageUp) { guide?.take(.page(-1)) == true ? .handled : .ignored }
        .onKeyPress(.pageDown) { guide?.take(.page(1)) == true ? .handled : .ignored }
        .onKeyPress("n") { guide?.take(.now) == true ? .handled : .ignored }
        .onKeyPress(.return) { (guide?.take(.press) ?? nav.press()) ? .handled : .ignored }
        .onKeyPress(.space) {
            if let guide { return guide.take(.details) ? .handled : .ignored }
            guard let id = nav.focus?.item, let ch = browse.shown.first(where: { $0.id == id }) else { return .ignored }
            details(ch)
            return .handled
        }
        .onKeyPress(.escape) { escape(); return .handled }
    }
}

/// A grid of any length of which only the rows in sight, and one or two around them, exist.
struct SightGrid<Cell: View>: View {
    let row: String
    let count: Int
    let columns: Int
    /// A row with the space under it.
    let tall: CGFloat
    let nav: CardNav
    @Binding var position: ScrollPosition
    /// What stands over the grid in the page.
    let above: CGFloat
    let id: (Int) -> String
    @ViewBuilder let cell: (Int) -> Cell
    @State private var seen = 0..<6

    var body: some View {
        let rows = (count + columns - 1) / columns
        Color.clear
            .frame(height: CGFloat(rows) * tall)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(seen.clamped(to: 0..<rows), id: \.self) { r in
                        HStack(alignment: .top, spacing: GridFit.gap) {
                            ForEach(Array((r * columns)..<min(count, (r + 1) * columns)), id: \.self) { i in cell(i).id(id(i)) }
                        }
                        .offset(y: CGFloat(r) * tall)
                    }
                }
            }
            .onGeometryChange(for: Range<Int>.self) { [tall] g in
                let top = -g.frame(in: .scrollView(axis: .vertical)).minY, page = g.bounds(of: .scrollView(axis: .vertical))?.height ?? 900
                let first = max(0, Int((top / tall).rounded(.down)) - 1)
                return first..<max(first + 1, Int(((top + page) / tall).rounded(.up)) + 1)
            } action: { if seen != $0 { seen = $0 } }
            .onChange(of: nav.target) { _, t in
                guard let t, t.id.row == row, let i = (0..<count).first(where: { id($0) == t.id.item }) else { return }
                let y = above + CGFloat(i / columns) * tall
                withAnimation(Motion.quick) { position.scrollTo(y: max(0, y - tall * 0.8)) }
            }
    }
}

/// One channel where it can be pointed at and pressed, with its star while it is lifted.
struct LiveCell: View {
    let live: LiveModel
    var browse: LiveBrowse?
    let nav: CardNav
    let row: String
    let channel: LiveChannel
    let on: (current: Programme?, next: Programme?)?
    let width: CGFloat
    var programmeFirst = false
    var onFirstPage = false
    let details: (LiveChannel) -> Void

    var body: some View {
        let id = CardID(row: row, item: channel.id)
        LiveTitled(live: live, channel: channel, programme: onFirstPage ? on?.current?.title : nil) { title in
            CardButton(id: id, nav: nav, press: { _ in live.play(channel) }) { lit in
                ChannelCard(channel: channel, on: on?.current, next: on?.next, title: title, now: live.now, width: width, lit: lit, favorite: live.favoriteIds.contains(channel.id), pinned: live.isPinned(channel),
                            programmeFirst: programmeFirst, onFirstPage: onFirstPage, follows: live.guide != nil, marksHidden: lit)
            }
            .overlay(alignment: .topTrailing) { CellButtons(live: live, nav: nav, id: id, channel: channel) { if let title { live.app.open(TitleRef(title.meta)) } else { details(channel) } } }
        }
        .panelMenu { ChannelMenu(live: live, browse: browse, channel: channel) { details(channel) } }
    }
}

/// What can be done with a channel without its menu, while its card is lifted.
private struct CellButtons: View {
    let live: LiveModel
    let nav: CardNav
    let id: CardID
    let channel: LiveChannel
    let details: () -> Void

    var body: some View {
        if nav.lit(id).on {
            let kept = live.isFavorite(channel), pinned = live.isPinned(channel)
            HStack(spacing: 6) {
                button("info", tr("View details"), details)
                button(pinned ? "pin.slash.fill" : "pin", pinned ? tr("Unpin channel") : tr("Pin to top")) { live.togglePin(channel) }
                button(kept ? "star.fill" : "star", kept ? tr("Remove from favorites") : tr("Add to favorites")) { live.toggleFavorite(channel) }
            }
            .padding(6)
            .transition(.opacity.animation(Motion.quick))
        }
    }

    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32).background(.black.opacity(0.55), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { nav.hover(id, $0) }
        .help(label).accessibilityLabel(label)
    }
}

/// The networks everybody knows, before the playlist's own order (top-networks-rows.tsx).
private struct NetworkRows: View {
    let live: LiveModel
    let browse: LiveBrowse
    let rows: [LiveModel.TopRow]
    let nav: CardNav
    let details: (LiveChannel) -> Void
    private static let cell: CGFloat = 132, tall: CGFloat = 74

    static func height(_ n: Int) -> CGFloat { CGFloat(n) * (22 + 12 + tall + 24 + 22) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(rows, id: \.row.id) { r in
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr(r.row.title)).font(Typeface.heading).foregroundStyle(Theme.ink).frame(height: 22)
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 12) {
                            ForEach(r.channels, id: \.channel.id) { n in
                                CardButton(id: CardID(row: "net-\(r.row.id)", item: n.channel.id), nav: nav, press: { _ in live.play(n.channel) }) { lit in
                                    VStack(spacing: 6) {
                                        ChannelLogo(channel: n.channel, width: 84, height: 44)
                                            .frame(width: Self.cell, height: Self.tall)
                                            .background(Theme.elevated, in: .rect(cornerRadius: Theme.cardRadius))
                                            .lift(lit, width: Self.cell)
                                        Text(verbatim: n.network.name).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1).frame(width: Self.cell, height: 18)
                                            .belowLift(lit, width: Self.cell, height: Self.tall)
                                    }
                                }
                                .panelMenu { ChannelMenu(live: live, browse: browse, channel: n.channel) { details(n.channel) } }
                                .accessibilityLabel(tr("Play {name}", ["name": n.channel.name]))
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .scrollClipDisabled()
                    .frame(height: Self.tall + 24)
                }
                .id("net-\(r.row.id)")
            }
        }
    }
}

// MARK: Groups

/// The playlist's groups: favourites, everything, and each one with how many it has (category-sidebar.tsx).
struct GroupsColumn: View {
    static let width: CGFloat = 250
    let live: LiveModel
    let browse: LiveBrowse
    /// The arrow keys are here.
    let keys: Bool
    @State private var filter = ""
    @State private var managing = false
    @FocusState private var typing: Bool

    private var groups: [String] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? live.lineup?.groups ?? [] : (live.lineup?.groups ?? []).filter { ArabicText.matches($0, q.lowercased()) }
    }

    static func step(_ live: LiveModel, _ browse: LiveBrowse, _ d: Int) {
        let all = [LiveBrowse.Pick.favorites, .all] + (live.lineup?.groups ?? []).map { .group($0) }
        let i = (all.firstIndex(of: browse.pick) ?? 0) + d
        if all.indices.contains(i) { browse.pick = all[i] }
    }

    var body: some View {
        let groups = groups, hidden = live.prefs.hidden
        VStack(alignment: .leading, spacing: 8) {
            PageSearchField(prompt: tr("Filter categories"), text: $filter, focus: $typing).padding(.trailing, 14)
                .onExitCommand { if filter.isEmpty { typing = false } else { filter = "" } }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 2) {
                        if filter.isEmpty {
                            GroupRow(live: live, browse: browse, pick: .favorites, title: tr("Favorites"), symbol: "star", count: live.favorites.count, keys: keys)
                            GroupRow(live: live, browse: browse, pick: .all, title: tr("All channels"), symbol: "tv", count: live.lineup?.channels.count ?? 0, keys: keys)
                        }
                        ForEach(groups, id: \.self) { g in
                            GroupRow(live: live, browse: browse, pick: .group(g), title: g, art: live.lineup?.logos[g], count: live.lineup?.counts[g] ?? 0, pinned: live.prefs.pinned.contains(g), keys: keys)
                        }
                        if groups.isEmpty, !filter.isEmpty {
                            VStack(spacing: 10) {
                                Text(tr("No categories match")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                                Button(tr("Clear filter")) { filter = "" }.buttonStyle(PillButton())
                            }
                            .padding(.vertical, 24)
                        }
                        if !hidden.isEmpty {
                            Button { withAnimation(Motion.quick) { managing.toggle() } } label: {
                                HStack {
                                    Text(tr("{n} hidden", ["n": "\(hidden.count)"])).foregroundStyle(Theme.inkSubtle)
                                    Spacer()
                                    Text(managing ? tr("Done") : tr("Manage")).foregroundStyle(Theme.inkMuted)
                                }
                                .font(Typeface.small).padding(.horizontal, 12).frame(height: 32).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 8)
                            if managing {
                                ForEach(hidden, id: \.self) { g in
                                    Button { live.change { $0.toggleHidden(g) } } label: {
                                        HStack { Text(verbatim: g).lineLimit(1); Spacer(); Image(systemName: "eye") }
                                            .font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, 12).frame(height: 32).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(tr("Unhide {name}", ["name": g]))
                                    .transition(.opacity)
                                }
                            }
                        }
                    }
                    .padding(.trailing, 14).padding(.bottom, 48)
                }
                .scrollIndicators(.never)
                .onChange(of: browse.pick) { _, p in if keys { withAnimation(Motion.quick) { proxy.scrollTo(p, anchor: .center) } } }
            }
        }
        .padding(.leading, Theme.pageInset - 12)
        .padding(.top, 6)
        .accessibilityLabel(tr("Channel categories"))
    }
}

/// The same groups in a menu, for a narrow window.
private struct GroupsMenu: View {
    let live: LiveModel
    let browse: LiveBrowse
    @State private var over = false

    var body: some View {
        let count: Int? = switch browse.pick {
        case .favorites: live.favorites.count
        case .all: live.lineup?.channels.count
        case .group(let g): live.lineup?.counts[g]
        }
        PanelMenu {
            pick(.favorites, tr("Favorites"))
            pick(.all, tr("All channels"))
            PanelRule()
            ForEach(live.lineup?.groups ?? [], id: \.self) { g in pick(.group(g), g) }
            if case .group(let g) = browse.pick {
                PanelRule()
                Button(live.prefs.pinned.contains(g) ? tr("Unpin from top") : tr("Pin category to top"), systemImage: "pin") { live.change { $0.togglePin(g) } }
                Button(tr("Hide category"), systemImage: "eye.slash") { live.change { $0.toggleHidden(g) } }
            }
            if !live.prefs.hidden.isEmpty {
                PanelMenu(tr("{n} hidden", ["n": "\(live.prefs.hidden.count)"])) {
                    ForEach(live.prefs.hidden, id: \.self) { g in Button(tr("Unhide {name}", ["name": g])) { live.change { $0.toggleHidden(g) } } }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(verbatim: name).lineLimit(1).frame(maxWidth: 260)
                if let count { Text(verbatim: count.formatted()).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle)
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).frame(height: 34)
            .background(over ? Theme.fillHover : Theme.fill, in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .accessibilityLabel(tr("Channel categories"))
    }

    private var name: String {
        switch browse.pick {
        case .favorites: tr("Favorites")
        case .all: tr("All channels")
        case .group(let g): g
        }
    }

    private func pick(_ p: LiveBrowse.Pick, _ title: String) -> some View {
        Toggle(title, isOn: Binding(get: { browse.pick == p }, set: { _ in withAnimation(Motion.quick) { browse.pick = p } }))
    }
}

private struct GroupRow: View {
    let live: LiveModel
    let browse: LiveBrowse
    let pick: LiveBrowse.Pick
    let title: String
    var symbol: String?
    var art: String?
    let count: Int
    var pinned = false
    let keys: Bool
    @State private var over = false

    var body: some View {
        let on = browse.pick == pick
        Button { withAnimation(Motion.quick) { browse.pick = pick } } label: {
            HStack(spacing: 10) {
                Group {
                    if let art { RemoteImage(art, width: 24, height: 18, contentMode: .fit) } else { Image(systemName: symbol ?? "folder").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle) }
                }
                .frame(width: 24, height: 18)
                Text(verbatim: title).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(on ? Theme.ink : Theme.inkMuted).lineLimit(1)
                Spacer(minLength: 4)
                Group {
                    if pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.inkSubtle) }
                    Text(verbatim: count.formatted()).font(Typeface.caption).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                }
                .opacity(buttons ? 0 : 1)
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(on ? keys ? Theme.fillHover : Theme.fill : over ? Theme.fillWell : .clear, in: .rect(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if buttons, case .group(let g) = pick {
                HStack(spacing: 0) {
                    small(pinned ? "pin.slash" : "pin", pinned ? tr("Unpin from top") : tr("Pin category to top")) { live.change { $0.togglePin(g) } }
                    small("eye.slash", tr("Hide category")) { live.change { $0.toggleHidden(g) } }
                }
                .padding(.trailing, 6)
                .transition(.opacity)
            }
        }
        .id(pick)
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .animation(Motion.quick, value: keys)
        .panelMenu {
            if case .group(let g) = pick {
                Button(pinned ? tr("Unpin from top") : tr("Pin category to top"), systemImage: pinned ? "pin.slash" : "pin") { live.change { $0.togglePin(g) } }
                Button(tr("Hide category"), systemImage: "eye.slash") { live.change { $0.toggleHidden(g) } }
            }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// In place of the count, under the pointer.
    private var buttons: Bool { if over, case .group = pick { true } else { false } }

    private func small(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.inkMuted).frame(width: 28, height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}
