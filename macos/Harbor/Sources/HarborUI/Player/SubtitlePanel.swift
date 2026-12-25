import HarborKit
import HarborPlayer
import SwiftUI
import UniformTypeIdentifiers

/// Everything about subtitles (subtitle-menu/): languages on the left, the tracks of one on the
/// right, and under them the search for more.
struct SubtitlePanel: View {
    let model: PlayerModel
    let finder: SubtitleFinder
    @State private var lang: String?
    @State private var place = Place.all
    @State private var onlyHI = false
    @State private var forcedOnly = false
    @State private var shown = 60

    enum Place: Hashable { case all, embedded, external }

    /// The search stays open until it is put away, as it was left.
    private var searching: Bool { finder.searchShown }

    var body: some View {
        let lines = self.lines
        VStack(spacing: 0) {
            header(lines.count)
            RateField(model: model)
            if searching {
                SubtitleSearchView(model: model, finder: finder, search: finder.search)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    languages(lines).frame(width: 178)
                    Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
                    list(lines)
                }
                .frame(height: 330)
            }
            PanelLine()
            footer
        }
        .onAppear { turnToChosen() }
        .onChange(of: searching) { if !searching { turnToChosen() } }
    }

    /// The list opens at the language of the one on screen.
    private func turnToChosen() {
        if let t = model.state.subtitleTracks.first(where: \.selected) { lang = lines.first { $0.track?.number == t.number }?.lang ?? langKey(t.lang) }
    }

    private func header(_ count: Int) -> some View {
        PanelHeader(title: tr("Subtitles"), count: count) {
            if finder.searching { ProgressView().controlSize(.small).help(tr("Searching every source for more subtitles…")) }
            SyncMenu(model: model) { withAnimation(Motion.quick) { lang = nil; place = .external } }
            RateMenu(model: model)
            IconChip(icon: "textformat.size", label: tr("Subtitle appearance")) { model.open(bar: .look) }
        }
    }

    // MARK: Languages

    private func languages(_ lines: [SubtitleLine]) -> some View {
        let on = model.state.subtitleTracks.contains(where: \.selected)
        let files = lines.filter { !$0.offer }, offers = Dictionary(grouping: lines.filter(\.offer), by: \.lang).mapValues(\.count)
        let counts = Dictionary(grouping: files, by: \.lang).mapValues(\.count)
        let mine = model.textLanguages
        let order = counts.keys.sorted { a, b in
            let x = mine.firstIndex(of: a) ?? .max, y = mine.firstIndex(of: b) ?? .max
            return x != y ? x < y : (counts[a]!, spokenLanguage(b)) > (counts[b]!, spokenLanguage(a))
        }
        return ScrollView(.vertical) {
            VStack(spacing: 2) {
                PanelRow(title: tr("Off"), chosen: !on, ticks: false) { model.pickSubtitle(nil) }
                PanelRow(title: tr("All languages"), chosen: on && lang == nil, ticks: false) { withAnimation(Motion.quick) { lang = nil } } trailing: { number(files.count) }
                ForEach(order, id: \.self) { l in
                    PanelRow(title: spokenLanguage(l), chosen: on && lang == l, ticks: false) { withAnimation(Motion.quick) { lang = l; shown = 60 } } trailing: { number(counts[l] ?? 0) }
                }
                if !offers.isEmpty {
                    Text(tr("Translations")).font(Typeface.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 2)
                    ForEach(offers.keys.sorted(), id: \.self) { l in
                        PanelRow(title: SubtitleLine.offerName(l), chosen: on && lang == l, ticks: false) { withAnimation(Motion.quick) { lang = l; shown = 60 } } trailing: { number(offers[l] ?? 0) }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
    }

    private func number(_ n: Int) -> some View { Text("\(n)").font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.5)) }

    // MARK: Tracks

    private var lines: [SubtitleLine] { SubtitleLine.all(model.state.subtitleTracks, finder) }

    private var filtered: [SubtitleLine] {
        lines.filter { l in
            (lang == nil ? !l.offer : l.lang == lang) && (place == .all || l.external == (place == .external))
                && (!onlyHI || l.hearingImpaired) && (!forcedOnly || l.forced)
        }
    }

    /// Without its counts where the words of a language are long.
    private func filters(own: Int?, external: Int?) -> some View {
        HStack(spacing: 6) {
            Chip(title: tr("All"), on: place == .all) { place = .all }
            Chip(title: tr("Embedded"), on: place == .embedded, count: own) { place = .embedded }
            Chip(title: tr("External"), on: place == .external, count: external) { place = .external }
            Spacer(minLength: 0)
            Chip(title: "HI", on: onlyHI) { onlyHI.toggle() }
            Chip(title: tr("Forced"), on: forcedOnly) { forcedOnly.toggle() }
        }
    }

    private func list(_ all: [SubtitleLine]) -> some View {
        let here = filtered
        let better = SubtitleLine.better(all)
        return VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                filters(own: all.count { !$0.external }, external: all.count(where: \.external))
                filters(own: nil, external: nil)
            }
            .padding(.horizontal, 10).padding(.bottom, 8)
            if let better {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 12))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("Better match")).font(.system(size: 12, weight: .semibold))
                        Text(better.title).font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 6)
                    Chip(title: tr("Use it"), on: true) { pick(better) }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.09)))
                .padding(.horizontal, 10).padding(.bottom, 8)
            }
            if here.isEmpty {
                PanelNote(text: finder.searching ? tr("Looking for subtitles…") : all.isEmpty ? tr("No subtitles found yet. Try the search at the bottom.") : tr("No tracks match these filters. Try toggling HI/SDH or Forced."))
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 2) {
                        ForEach(here.prefix(shown)) { row($0) }
                        if here.count > shown { Chip(title: tr("Load more")) { shown += 60 }.padding(.vertical, 8) }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 8)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ l: SubtitleLine) -> some View {
        let second = l.track?.second ?? false
        return PanelRow(title: l.title, detail: state(of: l) ?? l.detail, chosen: l.track?.selected ?? false) { pick(l) } trailing: {
            HStack(spacing: 5) {
                if l.found != nil, finder.fetching == l.found?.url || l.found.map({ finder.translating.contains($0.url) }) == true { ProgressView().controlSize(.mini) }
                ForEach(l.tags, id: \.self) { t in
                    Text(t).font(.system(size: 10, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.12))).foregroundStyle(.white.opacity(0.75))
                }
                if let p = l.percent, p > 0 { Text("\(p)%").font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(p >= 75 ? 0.9 : 0.5)) }
                if let save = model.saving(l.track) ?? l.found.flatMap({ f in l.offer ? nil : { model.save(f) } }) {
                    Button(action: save) { Image(systemName: "arrow.down.to.line").font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6)).help(tr("Download this subtitle")).accessibilityLabel(tr("Download this subtitle"))
                }
                if let t = l.track, !t.selected || second {
                    Button { model.pickSecond(second ? nil : t) } label: {
                        Text(tr("2nd")).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).frame(height: 20)
                            .foregroundStyle(second ? .black : .white.opacity(0.8))
                            .background(Capsule().fill(.white.opacity(second ? 0.95 : 0.12)))
                    }
                    .buttonStyle(.plain)
                    .help(second ? tr("Stop showing as second subtitle") : tr("Show as second subtitle"))
                }
            }
        }
    }

    private func state(of l: SubtitleLine) -> String? {
        guard let url = l.found?.url, l.track == nil else { return nil }
        if finder.translating.contains(url) { return tr("Translating… we'll add it when it's ready") }
        return finder.refused[url].map { $0 == .limited ? tr("Limit reached") : tr("Couldn't add, try again") }
    }

    private func pick(_ l: SubtitleLine) {
        if let t = l.track { model.pickSubtitle(t) } else if let f = l.found { model.use(f) }
    }

    // MARK: Foot

    private var footer: some View {
        HStack(spacing: 8) {
            Chip(title: searching ? tr("Hide search") : tr("Find more subtitles"), on: searching) { withAnimation(Motion.quick) { finder.searchShown.toggle() } }
            if !searching {
                Chip(title: tr("Search all sources again")) { finder.again() }.disabled(finder.searching).opacity(finder.searching ? 0.5 : 1)
            }
            Spacer(minLength: 0)
            if let note = finder.note { Text(note).font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2).transition(.opacity) }
            Chip(title: tr("Load file")) { model.chooseSubtitleFile() }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .animation(Motion.quick, value: finder.note)
    }
}

/// The ways to time the subtitle that shows.
private struct SyncMenu: View {
    let model: PlayerModel
    let find: () -> Void
    @State private var over = false

    var body: some View {
        let on = model.state.subtitleDelay != 0 || model.sync.isApplied
        PanelMenu {
            SyncMenuItems(sync: model.sync, delay: model.state.subtitleDelay, find: find, manual: { model.open(bar: .sync) }) { model.tools.closePanel() }
        } label: {
            Image(systemName: "clock.arrow.2.circlepath").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28)
                .foregroundStyle(on ? .black : .white)
                .background(Circle().fill(.white.opacity(on ? 0.95 : over ? 0.2 : 0.11)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).fixedSize()
        .help(tr("Subtitle sync")).accessibilityLabel(tr("Subtitle sync"))
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.14), value: over)
    }
}

// MARK: The bars over the film

/// Moves the subtitles in time while the film runs (sub-sync-bar.tsx).
struct SubtitleSyncBar: View {
    let model: PlayerModel
    @State private var before = 0.0

    var body: some View {
        let now = model.state.subtitleDelay
        HStack(spacing: 10) {
            Text(tr("Subtitle sync")).font(.system(size: 13, weight: .semibold))
            step("−0.5s", -0.5); step("−0.1s", -0.1)
            Text(delayText(now)).font(.system(size: 16, weight: .semibold).monospacedDigit()).frame(width: 78)
                .contentTransition(.numericText())
                .animation(Motion.quick, value: now)
            step("+0.1s", 0.1); step("+0.5s", 0.5)
            if now != 0 { Chip(title: tr("Reset to 0")) { model.moveSubtitles(to: 0) } }
            if abs(now - before) > 0.004 { Chip(title: tr("Discard changes")) { model.moveSubtitles(to: before); model.tools.set { model.tools.bar = nil } } }
            Chip(title: tr("Done"), on: true) { model.tools.set { model.tools.bar = nil } }
        }
        .padding(.horizontal, 20).frame(height: 56)
        .foregroundStyle(.white)
        .darkGlass(in: .capsule)
        .onAppear { before = now }
        .modifier(IdleAway(seconds: 12) { model.tools.set { model.tools.bar = nil } })
    }

    private func step(_ label: String, _ by: Double) -> some View { Chip(title: label) { model.moveSubtitles(to: model.state.subtitleDelay + by) } }
}

/// Goes away once nobody has touched the mouse or a key for a while.
struct IdleAway: ViewModifier {
    let seconds: Double
    /// Something of it is still open.
    var unless = false
    let action: () -> Void
    @State private var monitor: Any?
    @State private var last = Date()

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .keyDown, .leftMouseDragged]) { e in
                    MainActor.assumeIsolated { last = Date() }
                    return e
                }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
            .task(id: unless) {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    if unless || PanelDesk.hasKeys { last = Date() } else if Date().timeIntervalSince(last) > seconds { action(); return }
                }
            }
    }
}
