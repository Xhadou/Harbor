import HarborKit
import SwiftUI

extension EnvironmentValues {
    /// How tall a panel over the film may be.
    @Entry var panelRoom: CGFloat = 620
}

/// Another source for the film, swapped in where it is (stream-switcher.tsx).
struct SourcePanel: View {
    let model: PlayerModel
    let list: SourceList
    @Environment(\.panelRoom) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 80
    @State private var extra: CGFloat = 0
    @State private var place = ScrollPosition(edge: .top)

    private var host: RoomSource? { model.party?.hostSource(for: model.request.title, video: model.request.videoId, roomId: model.request.roomId) }

    var body: some View {
        Group { if model.kid { KidsSources(model: model, list: list) } else { all } }
            .onAppear { list.load(model.sourcesRequest); arrange(true) }
            .onChange(of: model.request.videoId) { list.load(model.sourcesRequest) }
            .onChange(of: list.desk.found.raw) { arrange(false) }
            .onChange(of: model.request.url) { arrange(true) }
            .onDisappear { list.holding = false }
    }

    private func arrange(_ asked: Bool) {
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { list.arrange(playing: model.request.url, host: host, asked: asked) }
    }

    private var all: some View {
        VStack(spacing: 0) {
            PanelHeader(title: tr("Switch stream"), count: list.listing.total > 0 ? list.listing.total : nil) {
                if list.listing.total > 0 {
                    FilterChip(count: list.narrow.active(mode: model.app?.setting("streamMode")?.string), open: list.filtersOpen) {
                        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { list.filtersOpen.toggle() }
                    }
                }
                ZStack {
                    if list.busy { ProgressView().controlSize(.small).transition(.opacity) } else {
                        IconChip(icon: "arrow.clockwise", label: tr("Refresh sources")) { list.load(model.sourcesRequest, again: true) }.transition(.opacity)
                    }
                }
                .frame(width: 28, height: 28)
            }
            if list.rows.isEmpty, !list.filtersOpen { waiting } else { rows }
            PanelNote(text: tr("Click any source to swap in place"))
        }
    }

    private var waiting: some View {
        HStack(spacing: 10) {
            if list.busy { ProgressView().controlSize(.small) }
            Text(list.busy ? tr("Searching sources…") : tr("No sources found")).font(Typeface.small).foregroundStyle(.white.opacity(0.6))
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 18)
        .transition(.opacity)
    }

    private var rows: some View {
        let some = list.rows.prefix(shown), most = max(120, room - 96)
        let tall = extra + CGFloat(some.count) * (SwitchRow.height + 2) + (list.rows.count > shown ? 46 : 0) + 8
        return ScrollView(.vertical) {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    if list.filtersOpen { SourceFilters(model: model, list: list) { arrange(true) }.transition(.opacity) }
                    if let host { HostSource(source: host, small: true).padding(.horizontal, 4).padding(.bottom, 8) }
                    if list.rows.isEmpty { PanelNote(text: tr("No sources found")) }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { now in
                    let grew = now > extra
                    extra = now
                    // The list keeps its place, and the filters would unfold out of sight above it.
                    if grew, list.filtersOpen { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { place.scrollTo(edge: .top) } }
                }
                LazyVStack(spacing: 2) {
                    ForEach(some) { r in
                        SwitchRow(model: model, list: list, row: r, match: host?.closeness(r.source.parsed), opening: model.connecting.now?.key == r.id) { pick(r) }.transition(.opacity)
                    }
                    if list.rows.count > shown { Chip(title: tr("Load more")) { shown += 80 }.padding(.vertical, 8) }
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
        .scrollPosition($place)
        .frame(height: min(max(tall, 1), most))
        .onHover(perform: hold)
        .onChange(of: list.narrow) { shown = 80 }
    }

    private func hold(_ on: Bool) { if on { list.holding = true } else if list.letGo() { arrange(false) } }

    private func pick(_ r: SourceSwitch.Row) {
        guard !r.isPlaying, model.connecting.now?.key != r.id else { return }
        model.app?.asking(r.source.parsed) { model.swap(to: r.source, key: r.id) }
    }
}

/// "Filters", with how many do something.
private struct FilterChip: View {
    let count: Int
    let open: Bool
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .semibold))
                Text(tr("Filters"))
                if count > 0 { Text("\(count)").monospacedDigit().foregroundStyle(.black).padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17).background(Capsule().fill(.white)).transition(.opacity) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
            }
            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(.white.opacity(over || open ? 0.2 : 0.11))).contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over).animation(Motion.quick, value: count)
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}

/// What narrows the list down (filters-menu.tsx), unfolded over it.
private struct SourceFilters: View {
    let model: PlayerModel
    let list: SourceList
    let changed: () -> Void

    var body: some View {
        let l = list.listing, mode = model.app?.setting("streamMode")?.string ?? "both", sort = model.app?.sourceSort ?? .default
        VStack(alignment: .leading, spacing: 14) {
            part(tr("Sources")) {
                Chip(title: tr("Both"), on: mode != "addons" && mode != "p2p") { set(mode: "both") }
                Chip(title: tr("Direct/debrid"), on: mode == "addons") { set(mode: "addons") }
                Chip(title: tr("P2P"), on: mode == "p2p") { set(mode: "p2p") }
            }
            part(tr("Sort")) {
                ForEach(SourceSort.allCases, id: \.self) { s in Chip(title: SourceSortMenu.name(s), on: s == sort) { model.app?.change("sourceSort", .string(s.rawValue)); changed() } }
            }
            if !l.qualities.isEmpty {
                part(tr("Quality")) {
                    Chip(title: tr("Any"), on: list.narrow.quality == nil) { list.narrow.quality = nil; changed() }
                    ForEach(l.qualities, id: \.quality) { q in Chip(title: q.quality.rawValue, on: list.narrow.quality == q.quality, count: q.count) { list.narrow.quality = q.quality; changed() } }
                }
            }
            if !l.formats.isEmpty {
                part(tr("Format")) {
                    Chip(title: tr("Any"), on: list.narrow.format == nil) { list.narrow.format = nil; changed() }
                    ForEach(l.formats, id: \.value) { f in Chip(title: PickerWords.choice(.source, f.value, names: [:]), on: list.narrow.format == f.value, count: f.count) { list.narrow.format = f.value; changed() } }
                }
            }
            if l.addons.count > 1 {
                part(tr("Addon")) {
                    Chip(title: tr("All addons"), on: list.narrow.addon == nil, count: l.total) { list.narrow.addon = nil; changed() }
                    ForEach(l.addons, id: \.key) { a in Chip(title: a.name, on: list.narrow.addon == a.key, count: a.count) { list.narrow.addon = a.key; changed() } }
                }
            }
            if l.uncached > 0 || l.otherLanguages > 0 || l.flagged > 0 {
                VStack(spacing: 8) {
                    if l.uncached > 0 { line(tr("Cached only"), tr("{n} uncached hidden", ["n": l.uncached]), list.narrow.cachedOnly) { list.narrow.cachedOnly.toggle() } }
                    if l.otherLanguages > 0 { line(tr("{langs} only", ["langs": LanguageMark.short(list.languages)]), tr("{n} hidden", ["n": l.otherLanguages]), list.narrow.languagesOnly) { list.narrow.languagesOnly.toggle() } }
                    if l.flagged > 0 { line(tr("Show flagged"), tr("{n} hidden by trust filter", ["n": l.flagged]), list.narrow.showsFlagged) { list.narrow.showsFlagged.toggle() } }
                }
            }
            if list.narrow.active(mode: mode) > 0 {
                Chip(title: tr("Reset filters")) { list.narrow = SourceSwitch(); if mode == "both" { changed() } else { set(mode: "both") } }.transition(.opacity)
            }
        }
        .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func set(mode: String) {
        model.app?.change("streamMode", .string(mode))
        Task { await list.desk.rankAgain(); changed() }
    }

    private func part(_ title: String, @ViewBuilder _ chips: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(Typeface.caption.weight(.medium)).foregroundStyle(.white.opacity(0.55))
            Flow(spacing: 6) { chips() }
        }
    }

    private func line(_ title: String, _ hint: String, _ on: Bool, _ flip: @escaping () -> Void) -> some View {
        let press = { flip(); changed() }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(hint).font(Typeface.caption).foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 8)
            WhiteSwitch(on: on, flip: press).accessibilityLabel(title)
        }
        .contentShape(Rectangle()).onTapGesture(perform: press)
    }
}

/// A source: what it is, whether it starts at once and how large it is, whose it is, and the file's whole name (switcher-row.tsx).
struct SwitchRow: View {
    let model: PlayerModel
    let list: SourceList
    let row: SourceSwitch.Row
    var match: RoomSource.Closeness?
    var opening = false
    /// Under its addon's name, which it needn't repeat.
    var grouped = false
    let pick: () -> Void
    @State private var over = false
    @State private var copied = false
    static let height: CGFloat = 90

    var body: some View {
        let s = row.source, p = s.parsed, stream = p.stream, name = p.fileLines
        Button(action: pick) {
            HStack(spacing: 11) {
                if !grouped {
                    SourceAddonMark(logo: list.logos[stream.addonId], name: stream.addonName).frame(width: 30, height: 30).background(.white.opacity(0.1)).clipShape(.rect(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { SourceMarks(source: p, drawn: model.app?.flag("showQualityBadge") ?? true).layoutPriority(1); Spacer(minLength: 0); marks(s) }.frame(height: 18)
                    if let app = model.app { SourceNumbers(source: p, center: app.extras.debrids, addon: grouped ? nil : stream.addonName) }
                    if let name { Text(name).font(Typeface.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(2).multilineTextAlignment(.leading) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10).frame(maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(p.fullWords)
        .overlay(alignment: .trailing) { copies(s).padding(.trailing, 6) }
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(row.isPlaying ? 0.12 : over ? 0.1 : 0)))
        .opacity(opening ? 0.6 : 1)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
        .animation(Motion.quick, value: opening)
    }

    @ViewBuilder private func marks(_ s: ScoredStream) -> some View {
        if let why = row.reason {
            Text(tr("Filtered")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.danger).padding(.horizontal, 8).frame(height: 20)
                .background(Theme.danger.opacity(0.18), in: .capsule).fixedSize()
                .help(tr("Hidden by filter: {reason}", ["reason": PickerWords.leftOut(SourcePick.label(why))]))
        }
        HostMatch(match: row.isPlaying ? nil : match)
        if row.isPlaying {
            HStack(spacing: 6) { MovingBars(on: !model.resting); Text(tr("Now Playing")) }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).fixedSize()
        } else {
            LanguageFlags(languages: s.parsed.audioLanguages)
            if let app = model.app { FirstOnes(most: 90) { StreamBadgeChips(desk: app.streamBadges, source: s, art: app.flag("showQualityBadge")) }.clipped() }
        }
    }

    /// Its link, for the one the pointer is on.
    private func copies(_ s: ScoredStream) -> some View {
        ZStack {
            if opening { ProgressView().controlSize(.small).transition(.opacity) } else if let app = model.app, SourceActions.has(s.parsed, app), let link = s.parsed.stream.link {
                IconChip(icon: copied ? "checkmark" : "link", label: tr(copied ? "Copied to clipboard" : link.hasPrefix("magnet:") ? "Copy magnet link" : "Copy link")) {
                    Clipboard.copy(link)
                    withAnimation(Motion.quick) { copied = true }
                    Task { try? await Task.sleep(for: .milliseconds(1400)); withAnimation(Motion.quick) { copied = false } }
                }
                .opacity(over || copied ? 1 : 0)
            }
        }
        .frame(width: 28, height: 28)
    }
}

/// Three flags at most, and how many more there are.
struct LanguageFlags: View {
    let languages: [String]

    var body: some View {
        if !languages.isEmpty {
            let shown = languages.prefix(3)
            HStack(spacing: 3) {
                ForEach(shown, id: \.self) { l in
                    if let f = LanguageMark.flag(l) { Text(f).font(.system(size: 13)) } else { Text(l == "Multi" ? "M" : LanguageMark.short([l])).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7)) }
                }
                if languages.count > shown.count { Text(verbatim: "+\(languages.count - shown.count)").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.6)) }
            }
            .fixedSize()
            .help(languages.joined(separator: ", "))
            .accessibilityElement(children: .ignore).accessibilityLabel(languages.joined(separator: ", "))
        }
    }
}

/// It plays: bars that move while it does.
struct MovingBars: View {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Image(systemName: "waveform").symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: on && !reduceMotion).accessibilityHidden(true)
    }
}

/// A child's: six at most, by number, with nothing to set (kids-switcher.tsx).
private struct KidsSources: View {
    let model: PlayerModel
    let list: SourceList

    var body: some View {
        let some = list.rows.prefix(6)
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Pick a video")).font(.system(size: 20, weight: .bold))
            Text(some.isEmpty && !list.busy ? tr("No videos right now. Ask a grown-up!") : tr("Tap one until your show plays nice and clear!"))
                .font(Typeface.body).foregroundStyle(.white.opacity(0.65)).padding(.top, 3)
            if some.isEmpty, list.busy { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 28) }
            VStack(spacing: 8) {
                ForEach(Array(some.enumerated()), id: \.element.id) { i, r in
                    let opening = model.connecting.now?.key == r.id
                    Button {
                        guard !r.isPlaying, !opening else { return }
                        model.app?.asking(r.source.parsed) { model.swap(to: r.source, key: r.id) }
                    } label: {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.isPlaying ? tr("Playing now") : tr("Video {n}", ["n": i + 1])).font(.system(size: 16, weight: .semibold))
                                Text(SourceSwitch.Quality(r.source.parsed).rawValue).font(Typeface.body).foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer(minLength: 0)
                            ZStack {
                                if opening { ProgressView().controlSize(.small) } else if r.isPlaying { MovingBars(on: !model.resting) } else { Image(systemName: "play.fill") }
                            }
                            .font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).background(Circle().fill(.white.opacity(0.12)))
                        }
                        .padding(.horizontal, 16).frame(height: 62)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(r.isPlaying ? 0.18 : 0.08))).contentShape(Rectangle())
                        .opacity(opening ? 0.6 : 1)
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                }
            }
            .padding(.top, some.isEmpty ? 0 : 16)
        }
        .padding(20)
    }
}
