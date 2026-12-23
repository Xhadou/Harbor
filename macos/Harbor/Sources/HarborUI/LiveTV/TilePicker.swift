import HarborKit
import SwiftUI

/// The channels of every playlist, for one tile (multiview/channel-picker.tsx).
struct TilePicker: View {
    let desk: MultiDesk
    let slot: Int
    /// Nil when nothing was picked.
    let picked: (LiveChannel?) -> Void
    private enum Group: Hashable { case all, favorites, group(String) }
    private static let columns = 4, cell: CGFloat = 176, gap: CGFloat = 16
    @State private var playlist: String?
    @State private var group = Group.all
    @State private var query = ""
    @State private var address = ""
    @State private var found: [LiveChannel] = []
    @State private var nav = CardNav()
    @FocusState private var searching: Bool
    @FocusState private var focused: Bool
    @FocusState private var typing: Bool

    private var shelf: ChannelPool.Shelf? { desk.pool?.shelf(playlist) }
    private var manual: LiveChannel? {
        let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return LiveAddress.isWeb(a) ? LiveChannel(id: "custom", name: "Custom stream", url: a) : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(tr("Add to tile {n}", ["n": "\(slot + 1)"])).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 12)
                if desk.poolLoading { ProgressView().controlSize(.small).transition(.opacity) }
                if (desk.pool?.each.count ?? 0) > 1 { playlists }
                PageSearchField(prompt: shelf.map { tr("Search {n} channels", ["n": $0.channels.count.formatted()]) } ?? tr("Loading channels…"), text: $query, focus: $searching)
                    .frame(width: 280)
                    .onSubmit { searching = false; nav.move(dx: 0, dy: 1) }
                    .onKeyPress(.downArrow) { searching = false; nav.move(dx: 0, dy: 1); return .handled }
                Button { picked(nil) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }.buttonStyle(PillButton(large: true)).keyboardShortcut(.cancelAction).accessibilityLabel(tr("Close"))
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            HStack(spacing: 0) {
                groups.frame(width: 220)
                channels.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 10) {
                Image(systemName: "link").foregroundStyle(Theme.inkSubtle)
                TextField("", text: $address, prompt: Text(tr("Or paste a stream URL")).foregroundStyle(Theme.inkSubtle)).textFieldStyle(.plain).font(Typeface.body).focused($typing)
                    .onSubmit { if let manual { picked(manual) } }
                Button(tr("Add")) { if let manual { picked(manual) } }.buttonStyle(PillButton(on: manual != nil, large: true)).disabled(manual == nil)
            }
            .padding(.leading, 24).padding(.trailing, 18).frame(height: 60)
            .background(Theme.fillWell)
        }
        .frame(width: 1060, height: 680)
        .background(Theme.surface)
        .animation(Motion.quick, value: desk.poolLoading)
        .onAppear {
            desk.gather()
            find()
            searching = true
        }
        .onChange(of: query) { find() }
        .onChange(of: group) { find() }
        .onChange(of: playlist) { group = .all; find() }
        .onChange(of: shelf?.channels.count) { find() }
    }

    private func find() {
        nav.set(nil)
        guard let shelf else { found = []; return }
        let g: String? = if case .group(let g) = group { g } else { nil }
        found = shelf.find(group: g, only: group == .favorites ? desk.live.favoriteIds : nil, query: query)
        let shown = found.prefix(ChannelPool.shown).map(\.id)
        nav.lines = { [.init(row: "tiles", items: shown, columns: Self.columns)] }
    }

    private var playlists: some View {
        let names = Dictionary(desk.live.sources.map { ($0.id, $0.name) }) { a, _ in a }
        return Menu {
            Picker("", selection: $playlist) {
                Text(tr("All playlists")).tag(String?.none)
                ForEach(desk.pool?.each ?? []) { s in Text(verbatim: "\(names[s.id] ?? tr("Playlist")) (\(s.channels.count.formatted()))").tag(String?.some(s.id)) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) { Text(verbatim: playlist.flatMap { names[$0] } ?? tr("All playlists")); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.inkSubtle) }
        }
        .menuStyle(.button).buttonStyle(PillButton(large: true)).menuIndicator(.hidden).fixedSize()
    }

    private var groups: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 2) {
                row(.favorites, tr("Favorites"), desk.live.favoriteIds.count)
                row(.all, tr("All channels"), shelf?.channels.count)
                ForEach(shelf?.groups ?? [], id: \.self) { g in row(.group(g), g, nil) }
            }
            .padding(.horizontal, 12).padding(.bottom, 20)
        }
        .scrollIndicators(.never)
    }

    private func row(_ g: Group, _ title: String, _ n: Int?) -> some View {
        let on = group == g
        return Button { withAnimation(Motion.quick) { group = g } } label: {
            HStack {
                Text(verbatim: title).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(on ? Theme.ink : Theme.inkMuted).lineLimit(1)
                Spacer(minLength: 4)
                if let n { Text(verbatim: n.formatted()).font(Typeface.caption).monospacedDigit().foregroundStyle(Theme.inkSubtle) }
            }
            .padding(.horizontal, 12).frame(height: 32).background(on ? Theme.fill : .clear, in: .rect(cornerRadius: Theme.controlRadius)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var bareFavorites: Bool { group == .favorites && query.isEmpty }

    @ViewBuilder private var channels: some View {
        if shelf == nil {
            ProgressView().controlSize(.large)
        } else if found.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: bareFavorites ? "star" : "tv").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.inkSubtle)
                Text(bareFavorites ? tr("No favorites yet. Star channels to pin them here.") : tr("No channels match. Try another group or paste a URL.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
        } else {
            let live = desk.live, now = live.now
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: Self.gap), count: Self.columns), spacing: 20) {
                        ForEach(found.prefix(ChannelPool.shown)) { ch in
                            CardButton(id: CardID(row: "tiles", item: ch.id), nav: nav, press: { _ in picked(ch) }) { lit in
                                ChannelCard(channel: ch, on: live.guide?.now(ch, now).current, now: now, width: Self.cell, lit: lit, favorite: live.favoriteIds.contains(ch.id))
                            }
                            .id(ch.id)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
                    if found.count > ChannelPool.shown {
                        Text(tr("Showing {shown} of {total}. Refine the search to see more.", ["shown": "\(ChannelPool.shown)", "total": found.count.formatted()]))
                            .font(Typeface.small).foregroundStyle(Theme.inkSubtle).padding(.bottom, 24)
                    }
                }
                .quiets(nav)
                .focusable(!searching && !typing).focusEffectDisabled().focused($focused)
                .task(id: searching || typing) { if !searching, !typing { await claimKeys($focused) } }
                .onSideKeys { nav.move(dx: $0, dy: 0); return .handled }
                .onKeyPress(.upArrow) { if !nav.move(dx: 0, dy: -1) { nav.set(nil); searching = true }; return .handled }
                .onKeyPress(.downArrow) { nav.move(dx: 0, dy: 1); return .handled }
                .onKeyPress(.return) { nav.press() ? .handled : .ignored }
                .onChange(of: nav.target) { _, t in if let t { withAnimation(Motion.quick) { proxy.scrollTo(t.id.item, anchor: .center) } } }
            }
        }
    }
}
