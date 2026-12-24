import HarborKit
import SwiftUI

/// The watchlist or the history, line by line: searched, sorted, and each line swiped or held for what can be done with it.
struct EntryList: View {
    let tab: LibraryTab
    @Environment(AppModel.self) private var app
    var body: some View {
        if let b = app.browse { Entries(session: b, tab: tab).id(ObjectIdentifier(b)) } else { WaitingPage() }
    }
}

private struct Entries: View {
    let session: BrowseSession
    let tab: LibraryTab
    @State private var learnt = 0
    @Environment(AppModel.self) private var app

    private var history: Bool { tab == .history }
    private var all: [LibraryEntry] { history ? session.historyEntries : session.savedEntries }

    var body: some View {
        let all = all, view = session[tab], _ = learnt
        let groups = view.groups(session.dated(all, by: view.sort), clock: session.browsing.clock)
        List {
            if session.libraryState == .failed, !all.isEmpty { KeptLine { Task { await session.loadLibrary() } }.plainLine().transition(.opacity) }
            if all.isEmpty, session.libraryState == .loading { ForEach(0..<8, id: \.self) { _ in LineWaiting() }.plainLine() }
            ForEach(groups) { g in
                Section { ForEach(g.items) { row($0).plainLine() } } header: { if groups.count > 1 || view.sort != .recent || view.byDate { ListHead(Words.current.text(g.title)) } }
            }
        }
        .pageList()
        .overlay { if groups.isEmpty { empty(all).transition(.opacity) } }
        .animation(Motion.open, value: groups).animation(Motion.quick, value: session.libraryState)
        .navigationTitle(history ? tr("History") : tr("Watchlist")).navigationBarTitleDisplayMode(.large)
        .searchable(text: Binding { session[tab].text } set: { session[tab].text = $0 }, prompt: history ? tr("Search history") : tr("Search your library")).autocorrectionDisabled()
        .toolbar { if !all.isEmpty { ToolbarItem(placement: .topBarTrailing) { EntryChoices(session: session, tab: tab) } } }
        .refreshable { await session.loadLibrary() }
        .readsLibrary(session).learnsYears(session, all, on: view.sort == .year, $learnt)
    }

    @ViewBuilder private func empty(_ all: [LibraryEntry]) -> some View {
        if all.isEmpty {
            switch session.libraryState {
            case .loading: EmptyView()
            case .failed: Failed(why: .unreachable) { Task { await session.loadLibrary() } }
            case .ready:
                if history { Nothing(symbol: "clock", title: tr("Nothing watched yet"), text: tr("Press play on something. It'll show up here once you start watching.")) }
                else { Nothing(symbol: "bookmark", title: tr("Your library is empty"), text: tr("Titles you save show up here. What you have watched is under History."), action: tr("Search")) { Way.shared.tab = .search } }
            }
        } else if !session[tab].text.isEmpty { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": session[tab].text])) }
        else { NoMatches { withAnimation(Motion.quick) { session[tab].kind = .all; session[tab].hideWatched = false } } }
    }

    private func row(_ e: LibraryEntry) -> some View {
        let t = TitleRef(e.item), year = e.year ?? e.ids.lazy.compactMap { session.ids.year($0) }.first
        let kept = history ? HistoryPlace.of(e, in: session.library.history, stremio: app.hasStremioLogin) : nil
        return TitleRow(title: t, row: history ? "history" : "watchlist", line: EntryWords.line(e, year: year, history: history), progress: e.watched ? nil : e.progress) {
            if let kept { Divider(); Button(tr("Remove from history"), systemImage: "clock.badge.xmark", role: .destructive) { app.clearHistory(e, at: kept) } }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: !history) {
            // The question comes first in the history, so its line doesn't leave before the answer.
            if let kept { Button(tr("Remove"), systemImage: "trash") { app.clearHistory(e, at: kept) }.tint(.red) }
            if !history, session.isSaved(t) { Button(tr("Remove"), systemImage: "bookmark.slash", role: .destructive) { app.takeOff(t) }.tint(.red) }
        }
        .swipeActions(edge: .leading) {
            if t.isMovie {
                let seen = session.isWatched(t)
                Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") { app.markFilm(t, !seen) }.tint(Theme.elevated)
            }
        }
    }
}
