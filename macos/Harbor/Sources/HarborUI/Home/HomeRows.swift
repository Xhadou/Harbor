import HarborKit
import SwiftUI

// Home's own rows, the ones Settings add to it, and arranging them where they stand
// (views/home/row-controls.tsx, customize-bar.tsx, new-episodes-section.tsx).

extension AppModel {
    var curatesHome: Bool { setting("homeMode")?.string != "classic" }

    func curatedRows() async -> [ShelfRow] {
        guard curatesHome, let b = browse, !b.isKid else { return [] }
        let specs = b.browsing.homeRows(), hidden = homeArrangement.hidden
        let lists = await b.browsing.firstTitles(specs)
        return zip(specs, lists).compactMap { s, list in
            var seen = Set<String>()
            let items = list.filter { seen.insert($0.id).inserted }.prefix(30).map(TitleRef.init)
            guard !items.isEmpty || hidden.contains(s.key) else { return nil }
            return ShelfRow(id: s.key, title: tr(s.title), addon: nil, type: items.first?.type ?? "movie", items: Array(items), key: s.key,
                            whole: CuratedHome.repeating.contains(s.key) ? true : nil)
        }
    }

    /// The curated Home: the first row leads as its Top 10, and no title stands in two rows.
    func curatedRowsFinished(_ rows: [ShelfRow], _ look: HomeArrangement) -> [ShelfRow] {
        guard curatesHome, let b = browse, !b.isKid else { return rows }
        var rows = rows
        func own(_ r: ShelfRow) -> Bool { r.id.hasPrefix("collection-") || r.addon == tr("Pinned") }
        if !look.hidden.contains("top10"), let i = rows.firstIndex(where: { !own($0) }), rows[i].items.count >= 10, rows[i].ranked != true {
            let r = rows[i]
            let name = r.title.localizedCaseInsensitiveContains("top") ? r.title : tr("Top 10 {name}", ["name": r.title])
            rows[i] = ShelfRow(id: r.id, title: name, addon: r.addon, type: r.type, items: Array(r.items.prefix(10)), key: r.key, ranked: true, whole: true)
        }
        let all = flag("homeShowAllAddonRows")
        return CuratedHome.apart(rows, id: { $0.items.map(\.id) }, whole: { own($0) || $0.whole == true || $0.ranked == true || all && !$0.id.hasPrefix("tmdb-") && !$0.id.hasPrefix("cinemeta-") }) { r, seen in
            var r = r
            r.items.removeAll { seen.contains($0.id) }
            return r
        }
    }

    /// Home's parts that a setting changes without loading it anew.
    func homeFollows(_ keys: Set<String>) {
        if !keys.isDisjoint(with: ["cwAdvanceNext", "cwHideCaughtUp", "animeCwEnd", "cwSources"]) { refreshContinue() }
        if keys.contains("cwSnapshotRetentionDays") { frames.kept.tidy(days: KeptFrames.days(settings), now: nowMs()); framesChanged() }
        if keys.contains("homeNewEpisodes"), let p = active { Task { await findNewEpisodes(p) } }
    }

    /// The cards ask for their pictures again.
    func framesChanged() { withAnimation(Motion.quick) { framesTurn += 1 } }

    // MARK: New episodes

    func findNewEpisodes(_ p: Profile) async {
        frames.kept.tidy(days: KeptFrames.days(settings), now: nowMs())
        guard flag("homeNewEpisodes"), !p.kid, !homeArrangement.hidden.contains("new-episodes") else {
            if !newEpisodes.isEmpty { withAnimation(Motion.quick) { newEpisodes = [] } }
            return
        }
        let places = privateWatching ? await vault.privatePlaces(p.syncId) : library.filter { !$0.removed || $0.temp }
        let shows = Array(places.filter { $0.type == "series" && $0.id.hasPrefix("tt") && $0.state?.lastWatched ?? $0.mtime != "" }.prefix(NewEpisodes.maxSeries))
        let pages = await showPages(shows)
        var seen: [String: Set<String>] = [:]
        for s in shows { if let m = pages[s.id] { seen[s.id] = await watched(m, place: s).episodes } }
        let gone = NewEpisodes.dismissed(store, owner: p.syncId)
        let watched = seen
        let found = await NewEpisodes.find(shows, now: nowMs(), episodesOf: { i in pages[i.id].map { ShowEpisodes(videos: $0.videos, poster: $0.poster) } }) { @Sendable i, _ in watched[i.id] ?? [] }
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { newEpisodes = found.filter { !gone.contains($0.key) } }
    }

    func dismissEpisodes(_ keys: [String]) {
        guard let p = active else { return }
        NewEpisodes.dismiss(store, owner: p.syncId, keys: keys)
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { newEpisodes.removeAll { keys.contains($0.key) } }
    }

    fileprivate func openEpisode(_ e: NewEpisode, from rect: CGRect?) {
        asked = (e.seriesId, e.videoId)
        open(TitleRef(id: e.seriesId, type: "series", name: e.seriesName, poster: e.poster), from: rect.map { PageOrigin(rect: $0, art: e.still ?? e.poster, aspect: 9 / 16) })
    }
}

extension NewEpisode: Identifiable { public var id: String { key } }

struct NewEpisodesRow: View {
    let model: AppModel
    let nav: CardNav
    let sizes: CardSizes
    static let row = "new-episodes"

    @MainActor static func line(_ model: AppModel) -> CardNav.Line { .init(row: row, items: model.newEpisodes.map(\.key)) }

    var body: some View {
        let items = model.newEpisodes, picture = sizes.wide * 9 / 16
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("New Episodes"), kicker: "\(items.count)")
                    .environment(\.rowTools, AnyView(QuietButton(title: tr("Dismiss all")) { model.dismissEpisodes(items.map(\.key)) }))
                Strip(row: Self.row, items: items, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words) { e, rect in model.openEpisode(e, from: rect) } card: { e, _, lit in
                    let _ = nav.clearing(CardID(row: Self.row, item: e.key)) { model.dismissEpisodes([e.key]) }
                    NewEpisodeCard(episode: e, width: sizes.wide, lit: lit) { model.dismissEpisodes([e.key]) }
                        .contextMenu {
                            Button(tr("Play"), systemImage: "play") {
                                model.launch(SourcesRequest(title: TitleRef(id: e.seriesId, type: "series", name: e.seriesName, poster: e.poster), videoId: e.videoId, startMs: nil))
                            }
                            Button(tr("More info"), systemImage: "info.circle") { model.openEpisode(e, from: nil) }
                            Divider()
                            Button(tr("Dismiss"), systemImage: "xmark") { model.dismissEpisodes([e.key]) }
                        }
                }
            }
            .id(Self.row)
            .transition(.opacity)
        }
    }
}

private struct NewEpisodeCard: View {
    let episode: NewEpisode
    let width: CGFloat
    let lit: Bool
    let dismiss: () -> Void
    @Environment(\.cardLook) private var look

    var body: some View {
        let height = width * 9 / 16
        VStack(alignment: .leading, spacing: 8) {
            CardPicture(episodeStill(episode.still, sharp: true) ?? episode.poster, width: width, height: height)
                .frame(width: width, height: height).background(Theme.elevated)
                .overlay(alignment: .topTrailing) { if lit { CardCross(label: tr("Dismiss"), action: dismiss).padding(8).transition(.opacity) } }
                .animation(Motion.quick, value: lit)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(episode.seriesName).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(tr("S{s} E{e}", ["s": episode.season, "e": episode.episode]) + (episode.title.isEmpty ? "" : " · \(episode.title)"))
                    .font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
            .belowLift(lit, width: width, height: height)
        }
    }
}

/// The cross that takes a card off its row.
struct CardCross: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.6), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

/// Words that press, beside a row's name.
struct QuietButton: View {
    let title: String
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(over ? Theme.ink : Theme.inkMuted).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over)
    }
}

// MARK: Arranging

extension EnvironmentValues {
    /// What stands at the end of a row's heading.
    @Entry var rowTools: AnyView?
}

/// A row of Home, with its buttons beside its name while Home is arranged.
struct ArrangedRow: ViewModifier {
    let model: AppModel
    let row: ShelfRow

    func body(content: Content) -> some View {
        content.environment(\.rowTools, model.arranging ? AnyView(RowTools(model: model, row: row)) : nil)
    }
}

private struct RowTools: View {
    let model: AppModel
    let row: ShelfRow

    var body: some View {
        let key = row.key ?? row.id, look = model.homeArrangement
        let keys = look.ordered(model.center.homeChoices.map(\.key)), shown = model.home.rows.map { $0.key ?? $0.id }
        let at = shown.firstIndex(of: key) ?? 0, numbered = look.numerals.contains(key), leads = look.heroSource == key
        HStack(spacing: 2) {
            SettingIcon(symbol: "chevron.up", label: tr("Move up")) { place(key, at: shown[at - 1], keys) }.disabled(at == 0)
            SettingIcon(symbol: "chevron.down", label: tr("Move down")) { place(key, at: shown[at + 1], keys) }.disabled(at >= shown.count - 1)
            SettingIcon(symbol: numbered ? "list.number" : "textformat.123", label: numbered ? tr("Show as a normal row") : row.items.count >= 10 ? tr("Show as a Top 10 with big numerals") : tr("Needs at least 10 titles for the Top 10 look")) {
                model.arrangeHome { $0 = HomeArrangement.number($0, key, !numbered) }
            }
            .disabled(!numbered && row.items.count < 10)
            SettingIcon(symbol: leads ? "star.fill" : "star", label: leads ? tr("Stop feeding the hero carousel (back to automatic)") : tr("Feature this catalog in the hero carousel")) {
                model.arrangeHome { $0 = HomeArrangement.feature($0, leads ? nil : key) }
            }
            .disabled(!leads && !row.items.contains { $0.backdrop != nil })
            SettingIcon(symbol: "pencil", label: tr("Rename row")) { rename(key) }
            SettingIcon(symbol: "eye.slash", label: tr("Hide row")) { model.arrangeHome { $0 = HomeArrangement.hide($0, key, true) } }
        }
        .fixedSize()
    }

    private func place(_ key: String, at other: String, _ keys: [String]) { model.arrangeHome { $0 = HomeArrangement.place($0, key, at: other, among: keys) } }

    private func rename(_ key: String) {
        let own = model.center.homeChoices.first { $0.key == key }?.name ?? row.title, now = model.homeArrangement.renamed[key] ?? own, model = model
        model.desk.ask { close in
            NameDialog(title: tr("Rename row"), placeholder: own, text: now, action: tr("common.save"), go: { typed in
                let name = typed.trimmingCharacters(in: .whitespaces) == own ? "" : typed
                model.arrangeHome { $0 = HomeArrangement.rename($0, key, name) }
            }, close: close, blankAllowed: true)
        }
    }
}

/// The end of Home: begins arranging it, and while it is arranged lists what is hidden.
struct ArrangeHome: View {
    let model: AppModel

    var body: some View {
        let look = model.homeArrangement, hidden = model.center.homeChoices.filter { look.hidden.contains($0.key) }
        VStack(alignment: .leading, spacing: 14) {
            if model.arranging, !hidden.isEmpty {
                Text(tr("Hidden")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { ForEach(hidden, content: chip) }
                    ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(hidden, content: chip) } }.scrollIndicators(.never)
                }
            }
            HStack(spacing: 10) {
                Button(model.arranging ? tr("Done editing") : tr("Customize home"), systemImage: model.arranging ? "checkmark" : "slider.horizontal.3") {
                    withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { model.arranging.toggle() }
                }
                .buttonStyle(.setting)
                if model.arranging {
                    Button(tr("Reset")) { model.arrangeHome { $0 = HomeArrangement.reset($0) } }.buttonStyle(.setting).transition(.opacity)
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .transition(.opacity)
    }

    private func chip(_ c: HomeChoice) -> some View {
        Button(look(c), systemImage: "eye") { model.arrangeHome { $0 = HomeArrangement.hide($0, c.key, false) } }
            .buttonStyle(.setting).help(tr("Show row"))
    }

    private func look(_ c: HomeChoice) -> String { model.homeArrangement.renamed[c.key] ?? c.name }
}
