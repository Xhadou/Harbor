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
        let lines = LibraryLine.lines(places: Set(app.places), saved: saved.count, downloads: app.extras.downloads.items.count, collections: session.mine.count, history: session.historyEntries.count, news: app.extras.reminders.unseen.count)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines) { l in
                    CountRow(symbol: l.part.symbol, title: l.part.name, count: l.count) { go(l.part) }
                    if l.id != lines.last?.id { Divider().padding(.leading, size.isAccessibilitySize ? Theme.inset : 60) }
                }
                if session.libraryState == .failed, !saved.isEmpty { KeptLine { Task { await session.loadLibrary() } }.padding(.horizontal, Theme.inset).padding(.top, 14).transition(.opacity) }
                VStack(spacing: 0) { recent(saved, shown, view) }.padding(.top, 26)
            }
            .padding(.top, 4).padding(.bottom, 40)
        }
        .background(Theme.canvas).navigationTitle(tr("Library")).toolbarTitleDisplayMode(.inlineLarge)
        .animation(Motion.open, value: shown.map(\.id)).animation(Motion.quick, value: session.libraryState)
        .refreshes { await session.loadLibrary() }
        .readsLibrary(session).learnsYears(session, saved, on: view.sort == .year, $learnt)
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
        }
    }
}

extension LibraryLine.Part {
    var symbol: String {
        switch self { case .watchlist: "bookmark"; case .downloads: "arrow.down.circle"; case .collections: "rectangle.stack"; case .history: "clock"; case .calendar: "calendar" }
    }
    @MainActor var name: String {
        switch self { case .watchlist: tr("Watchlist"); case .downloads: Place.downloads.title; case .collections: tr("Collections"); case .history: tr("History"); case .calendar: Place.calendar.title }
    }
}

/// A place to go to, and how much is there.
struct CountRow: View {
    let symbol: String
    let title: String
    let count: Int?
    let go: () -> Void
    @ScaledMetric(relativeTo: .title3) private var mark: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var size

    init(symbol: String, title: String, count: Int? = nil, go: @escaping () -> Void) { self.symbol = symbol; self.title = title; self.count = count; self.go = go }

    var body: some View {
        Button(action: go) {
            Group {
                // The largest words have the width to themselves.
                if size.isAccessibilitySize { VStack(alignment: .leading, spacing: 0) { name; number }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading) }
                else {
                    HStack(spacing: 14) {
                        NavigationMark(["bookmark": "watchlist", "arrow.down.circle": "downloads", "rectangle.stack": "collections", "clock": "history"][symbol] ?? symbol, size: mark * 0.9, fallback: symbol).foregroundStyle(Theme.ink).frame(width: mark)
                        name
                        Spacer(minLength: 10)
                        number
                        Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle)
                    }
                }
            }
            .padding(.horizontal, Theme.inset).frame(minHeight: 52).contentShape(.rect)
        }
        .buttonStyle(RowPress()).animation(Motion.quick, value: count)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(count.map { "\($0)" } ?? "").accessibilityAddTraits(.isButton).accessibilityAction { go() }
    }

    private var name: some View { Text(verbatim: title).font(.title3).foregroundStyle(Theme.ink).multilineTextAlignment(.leading) }
    @ViewBuilder private var number: some View {
        if let count { Text(count, format: .number.locale(Locale(identifier: Words.current.language))).font(.body).monospacedDigit().foregroundStyle(Theme.inkMuted).contentTransition(.numericText()) }
    }
}

/// A line lights up under the finger, as the system's own lists do.
private struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.background(configuration.isPressed ? Theme.surface : .clear).animation(Motion.press, value: configuration.isPressed) }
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
