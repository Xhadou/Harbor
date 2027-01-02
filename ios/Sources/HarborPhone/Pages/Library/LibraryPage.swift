import HarborKit
import SwiftUI

/// What the profile has: the places in it with how much is there, and what it saved last.
struct LibraryPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let b = app.browse { LibraryHome(session: b).id(ObjectIdentifier(b)) } else { WaitingPage() }
    }
}

private struct LibraryHome: View {
    let session: BrowseSession
    @State private var learnt = 0
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    private var view: LibraryView {
        var v = session[.saved]
        v.byDate = false; v.text = ""
        return v
    }

    var body: some View {
        let saved = session.savedEntries, view = view, _ = learnt
        let shown = view.groups(session.dated(saved, by: view.sort), clock: session.browsing.clock).flatMap(\.items).map { TitleRef($0.item) }
        // The card is of the whole list, whatever the wall below is narrowed to.
        let posters = view.everything.groups(session.dated(saved, by: view.sort), clock: session.browsing.clock).flatMap(\.items).prefix(3).map { TitleRef($0.item) }
        let lines = LibraryLine.lines(places: Set(app.places), saved: saved.count, downloads: app.extras.downloads.items.count, collections: session.mine.count, history: session.historyEntries.count, news: app.extras.reminders.unseen.count, letterboxd: app.extras.sites.letterboxdOn)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                doors(lines, posters: posters)
                if session.libraryState == .failed, !saved.isEmpty { KeptLine { Task { await session.loadLibrary() } }.padding(.horizontal, Theme.inset).padding(.top, 14).transition(.opacity) }
                VStack(spacing: 0) { recent(saved, shown, view) }.padding(.top, 26)
            }
            .padding(.top, 4).padding(.bottom, 40)
        }
        .background(alignment: .top) { SearchGlow(colour: app.active?.color).ignoresSafeArea() }
        .background(Theme.canvas).navigationTitle(tr("Library")).toolbarTitleDisplayMode(.inlineLarge)
        .animation(Motion.open, value: shown.map(\.id)).animation(Motion.quick, value: session.libraryState)
        .refreshes { await session.loadLibrary() }
        .readsLibrary(session).learnsYears(session, saved, on: view.sort == .year, $learnt)
    }

    /// The watchlist as one large card, the other places as tiles two by two; an odd one out takes the width.
    private func doors(_ lines: [LibraryLine], posters: [TitleRef]) -> some View {
        let tiles = lines.filter { $0.part != .watchlist }, across = size.isAccessibilitySize ? 1 : 2
        return VStack(spacing: Theme.gap) {
            if let saved = lines.first(where: { $0.part == .watchlist }) { WatchlistCard(count: saved.count ?? 0, posters: posters) { go(.watchlist) } }
            ForEach(Array(stride(from: 0, to: tiles.count, by: across)), id: \.self) { i in
                HStack(spacing: Theme.gap) {
                    ForEach(Array(tiles[i..<min(i + across, tiles.count)])) { l in LibraryTile(line: l) { go(l.part) } }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.inset)
    }

    @ViewBuilder private func recent(_ saved: [LibraryEntry], _ shown: [TitleRef], _ view: LibraryView) -> some View {
        if saved.isEmpty {
            switch session.libraryState {
            case .loading: TitleWall(id: "recent", items: [], going: true)
            case .failed: Failed(why: .unreachable) { Task { await session.loadLibrary() } }.frame(minHeight: 340)
            case .ready: Nothing(symbol: "bookmark", title: tr("Your library is empty"), text: tr("Titles you save show up here. What you have watched is under History."), action: tr("Search")) { Way.shared.tab = .search }.frame(minHeight: 340)
            }
        } else {
            HStack {
                Text(EntryWords.sorted(view.sort)).font(.title3.bold()).foregroundStyle(Theme.ink).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                EntryChoices(session: session, tab: .saved, dates: false)
            }
            .padding(.leading, Theme.inset).padding(.trailing, Theme.inset - 10).padding(.bottom, 6)
            if shown.isEmpty { NoMatches { withAnimation(Motion.quick) { session[.saved].kind = .all; session[.saved].hideWatched = false } }.frame(minHeight: 300) }
            else { TitleWall(id: "recent", items: shown) }
        }
    }

    private func go(_ p: LibraryLine.Part) {
        switch p {
        case .watchlist: Way.shared.open(.saved)
        case .history: Way.shared.open(.history)
        case .downloads: Way.shared.open(.downloads)
        case .collections: Way.shared.open(.collections)
        case .calendar: Way.shared.open(.calendar)
        case .letterboxd: Way.shared.open(.letterboxd)
        }
    }
}

extension LibraryLine.Part {
    var symbol: String {
        switch self { case .watchlist: "bookmark"; case .downloads: "arrow.down.circle"; case .collections: "rectangle.stack"; case .history: "clock"; case .calendar: "calendar"; case .letterboxd: "film" }
    }
    @MainActor var name: String {
        switch self { case .watchlist: tr("Watchlist"); case .downloads: Place.downloads.title; case .collections: tr("Collections"); case .history: tr("History"); case .calendar: Place.calendar.title; case .letterboxd: "Letterboxd" }
    }
}

/// The watchlist with three of its posters fanned.
private struct WatchlistCard: View {
    let count: Int
    let posters: [TitleRef]
    let go: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Button(action: go) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Watchlist")).font(.title2.bold()).foregroundStyle(Theme.ink)
                    Text(tr("{n} titles", ["n": count])).font(.subheadline).foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                if !size.isAccessibilitySize, !posters.isEmpty {
                    ZStack {
                        ForEach(Array(posters.enumerated().reversed()), id: \.element.id) { n, t in
                            Art(url: t.poster, side: 96).frame(width: 60, height: 90).clipShape(.rect(cornerRadius: 8)).shadow(color: .black.opacity(0.5), radius: 5)
                                .rotationEffect(.degrees(Double(n - 1) * 9)).offset(x: CGFloat(n - 1) * 30, y: n == 1 ? -3 : 3)
                        }
                    }
                    .frame(width: 130, height: 104).accessibilityHidden(true)
                }
            }
            .padding(18).frame(minHeight: 132)
            .background(Theme.surface, in: .rect(cornerRadius: 20)).contentShape(.rect)
        }
        .buttonStyle(.sinks).animation(Motion.quick, value: count)
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Watchlist")).accessibilityValue("\(count)").accessibilityAddTraits(.isButton).accessibilityAction { go() }
    }
}

/// A place with its count, large.
private struct LibraryTile: View {
    let line: LibraryLine
    let go: () -> Void

    private var note: String? {
        switch line.part {
        case .downloads: tr("on this phone")
        case .collections: tr("yours")
        case .history: tr("watched")
        case .calendar: line.count == nil ? nil : tr("new episodes")
        case .letterboxd: tr("Watchlist")
        case .watchlist: nil
        }
    }

    var body: some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    // The calendar has a number only when there is news, and Letterboxd isn't asked before it is opened.
                    Text(line.count ?? 0, format: .number.locale(Locale(identifier: Words.current.language))).font(.largeTitle.bold()).monospacedDigit().foregroundStyle(Theme.ink)
                        .contentTransition(.numericText()).opacity(line.count == nil ? 0 : 1)
                    Spacer(minLength: 4)
                    NavigationMark(["bookmark": "watchlist", "arrow.down.circle": "downloads", "rectangle.stack": "collections", "clock": "history"][line.part.symbol] ?? line.part.symbol, size: 20, fallback: line.part.symbol)
                        .foregroundStyle(Theme.inkMuted)
                }
                Text(verbatim: line.part.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: note ?? " ").font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14).background(Theme.surface, in: .rect(cornerRadius: Theme.card)).contentShape(.rect)
        }
        .buttonStyle(.sinks).animation(Motion.quick, value: line.count)
        .accessibilityElement(children: .ignore).accessibilityLabel(line.part.name).accessibilityValue(line.count.map { "\($0)" } ?? "").accessibilityAddTraits(.isButton).accessibilityAction { go() }
    }
}

/// It couldn't be read just now, and what is there was kept from the last time.
struct KeptLine: View {
    let retry: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            QuietLine(symbol: Reach.shared.on ? "wifi.exclamationmark" : "wifi.slash", words: Reach.shared.on ? tr("This is what was here last time.") : tr("You're offline. This is what was here last time."))
            if Reach.shared.on { Button(tr("Try again"), action: retry).font(.footnote.weight(.semibold)).frame(minHeight: 44).buttonStyle(.plain) }
        }
    }
}

struct NoMatches: View {
    let clear: () -> Void
    var body: some View { Nothing(symbol: "line.3.horizontal.decrease", title: tr("No matches for these filters."), action: tr("Show everything"), go: clear) }
}

/// How a list of the library's is sorted, and what is left out of it.
struct EntryChoices: View {
    let session: BrowseSession
    let tab: LibraryTab
    /// Whether it can stand in groups by date.
    var dates = true
    @Environment(AppModel.self) private var app

    private func set<V>(_ path: WritableKeyPath<LibraryView, V>) -> Binding<V> {
        Binding { session[tab][keyPath: path] } set: { v in withAnimation(Motion.open) { session[tab][keyPath: path] = v } }
    }

    var body: some View {
        let on = session[tab].isNarrowed
        Menu {
            Picker(tr("Sort"), selection: Binding { session[tab].sort } set: { s in withAnimation(Motion.open) { session[tab].sort = s }; app.change("librarySort", .string(s.rawValue)) }) {
                ForEach(LibrarySort.allCases, id: \.self) { Text(EntryWords.sort($0)).tag($0) }
            }
            Picker(tr("Type"), selection: set(\.kind)) {
                Text(tr("All")).tag(LibraryKind.all); Text(tr("Movies")).tag(LibraryKind.movie); Text(tr("Shows")).tag(LibraryKind.series)
            }
            Section {
                if tab == .saved { Toggle(tr("Hide watched"), isOn: set(\.hideWatched)) }
                if dates { Toggle(tr("Group by date"), isOn: set(\.byDate)).disabled(session[tab].sort != .recent) }
            }
        } label: { Image(systemName: "line.3.horizontal.decrease").font(.body.weight(on ? .bold : .regular)).foregroundStyle(on ? Color.black : Theme.ink).frame(width: 34, height: 34).background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.clear), in: .circle).frame(width: 44, height: 44).contentShape(.rect) }
            // As large as the bar's own buttons, which don't grow either.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge).menuOrder(.fixed).sensoryFeedback(.selection, trigger: session[tab].sort).sensoryFeedback(.selection, trigger: session[tab].kind)
            .accessibilityLabel(tr("Filter")).accessibilityAddTraits(on ? .isSelected : [])
    }
}

@MainActor
enum EntryWords {
    static func sorted(_ s: LibrarySort) -> String { switch s { case .recent: tr("Recently added"); case .title: tr("A to Z"); case .year: tr("By year") } }
    static func sort(_ s: LibrarySort) -> String { switch s { case .recent: tr("Recent"); case .title: tr("A to Z"); case .year: tr("By year") } }

    /// What of it was seen: "Watched", "43m left".
    static func seen(_ e: LibraryEntry) -> String? {
        if e.watched { return tr("Watched") }
        guard e.progress > 0, let left = e.leftMs, left > 0 else { return nil }
        let m = max(1, left / 60_000)
        return m < 60 ? tr("{m}m left", ["m": m]) : tr("{h}h {m}m left", ["h": m / 60, "m": m % 60])
    }

    static func day(_ ms: Int?) -> String? {
        ms.map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: Words.current.language)).day().month(.abbreviated)) }
    }

    /// The line under its name, in the history or on the watchlist. There a show stands for all of it, and what was
    /// seen is only its last episode.
    static func line(_ e: LibraryEntry, year: Int?, history: Bool) -> String {
        if history { return TitleLine.joined([e.episode.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) } ?? (e.isMovie ? tr("Movie") : tr("TV show")), seen(e), day(e.date)]) }
        return TitleLine.joined([e.isMovie ? tr("Movie") : tr("TV show"), year.map(String.init), e.isMovie || !e.watched ? seen(e) : nil])
    }
}
