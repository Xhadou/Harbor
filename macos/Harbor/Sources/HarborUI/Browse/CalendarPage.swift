import HarborKit
import Observation
import SwiftUI

/// The month the Calendar shows and what comes out in it, kept while the profile is in use.
@MainActor
@Observable
final class CalendarModel {
    enum State: Equatable { case loading, ready, failed(BrowseFailure) }

    private(set) var year: Int
    private(set) var month: Int
    private(set) var state = State.loading
    private(set) var releases: [Release] = []
    /// Whether the last change went to a later month, for the way it moves.
    private(set) var forward = true
    var source: CalendarSource
    var kind = ReleaseFilter.Kind.all
    var onlySaved = false
    var dubbed = false
    @ObservationIgnored private unowned let session: BrowseSession
    @ObservationIgnored private var calendar: ReleaseCalendar?
    @ObservationIgnored private var kept: [String: [Release]] = [:]
    @ObservationIgnored private var asked = ""

    init(_ session: BrowseSession) {
        self.session = session
        source = CalendarSource(settings: session.settings)
        let now = session.browsing.clock.wall()
        (year, month) = (now.year, now.month)
    }

    var key: String { "\(source)|\(year)-\(month)|\(dubbed && source == .anime)" }
    var isNow: Bool { let n = session.browsing.clock.wall(); return n.year == year && n.month == month }

    func go(_ by: Int) {
        forward = by > 0
        let m = year * 12 + month - 1 + by
        withAnimation(Motion.pick(Motion.open, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) {
            (year, month) = (m / 12, m % 12 + 1)
            settle()
        }
    }

    func today() { let n = session.browsing.clock.wall(); let by = (n.year * 12 + n.month) - (year * 12 + month); if by != 0 { go(by) } }

    /// What is known of the month already stands at once.
    private func settle() {
        releases = kept[key] ?? []
        state = kept[key] == nil ? .loading : .ready
    }

    func load(again: Bool = false) async {
        let key = key
        if asked != key { withAnimation(Motion.quick) { settle() } }
        asked = key
        if kept[key] != nil, !again { return }
        if again { withAnimation(Motion.quick) { state = .loading } }
        do {
            if calendar == nil {
                async let trakt = session.trackers.session(session.profile.syncId, .trakt)
                async let simkl = session.trackers.session(session.profile.syncId, .simkl)
                calendar = ReleaseCalendar(browsing: session.browsing, settings: session.settings, trakt: await trakt, simkl: await simkl, appVersion: AppModel.version)
            }
            if source == .library, session.libraryState == .loading { await session.loadLibrary() }
            let list = try await calendar!.month(year, month, from: source, library: session.library, dubbed: dubbed) { [weak self] part in
                Task { @MainActor in
                    guard let self, self.key == key, self.state == .loading, !part.isEmpty else { return }
                    withAnimation(Motion.quick) { self.releases = part }
                }
            }
            kept[key] = list
            guard self.key == key else { return }
            withAnimation(Motion.quick) { releases = list; state = .ready }
        } catch is CancellationError {
        } catch {
            guard self.key == key else { return }
            withAnimation(Motion.quick) { state = .failed((error as? BrowseFailure) ?? .unreachable) }
        }
    }

    /// The library changed: its calendar is made again.
    func libraryChanged() { kept = kept.filter { !$0.key.hasPrefix("library|") } }

    var shown: [Release] { ReleaseFilter(kind, onlySaved: onlySaved && source != .library ? session.library.saved : nil)(releases) }
    func count(_ k: ReleaseFilter.Kind) -> Int { ReleaseFilter(k, onlySaved: onlySaved && source != .library ? session.library.saved : nil)(releases).count }
}

/// What comes out when: a month at a glance, or its days one under the other (calendar.tsx).
struct CalendarPage: View {
    let model: AppModel
    let session: BrowseSession
    @Bindable var calendar: CalendarModel
    @AppStorage("calendarList") private var asList = false
    @AppStorage("calendarMonday") private var monday = false
    @State private var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @State private var day: String?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, session: BrowseSession) {
        self.model = model; self.session = session
        calendar = session.calendar
    }

    private var month: ReleaseMonth { ReleaseMonth(year: calendar.year, month: calendar.month, releases: calendar.shown, mondayFirst: monday, clock: session.browsing.clock) }

    var body: some View {
        let month = month
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if viewport.width > 0 {
                        head
                        controls.padding(.top, 22).padding(.bottom, 24)
                        ZStack(alignment: .topLeading) {
                            page(month)
                                .id("\(calendar.year)-\(calendar.month)-\(asList)")
                                .transition(reduceMotion ? .opacity : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(x: calendar.forward ? 60 : -60)),
                                    removal: .opacity.combined(with: .offset(x: calendar.forward ? -60 : 60))))
                        }
                    }
                }
                .padding(.bottom, 56)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .quiets(nav)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty && day == nil, model: model)
        .onAppear { nav.lines = lines; model.extras.reminders.clearUnseen() }
        .task(id: calendar.key) { await calendar.load() }
    }

    private func lines() -> [CardNav.Line] {
        asList ? month.busy().map { .init(row: $0.date, items: $0.releases.map(\.id), columns: 1) }
            : [.init(row: "month", items: month.days.map(\.date), columns: 7)]
    }

    // MARK: The top

    private var head: some View {
        PageHeading(title: Days.month(calendar.year, calendar.month)) {
            HStack(spacing: 8) {
                if !calendar.isNow { Button(tr("Today"), action: calendar.today).buttonStyle(PillButton(large: true)).transition(.opacity) }
                RemindersMenu(model: model)
                arrow("chevron.backward", tr("Previous month")) { calendar.go(-1) }
                arrow("chevron.forward", tr("Next month")) { calendar.go(1) }
            }
        }
        .contentTransition(.opacity)
    }

    private func arrow(_ symbol: String, _ name: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 8) }
            .buttonStyle(PillButton(large: true))
            .accessibilityLabel(name)
            .help(name)
    }

    private var controls: some View {
        FlowLine(spacing: 12) {
            PillPicker([(false, tr("Month")), (true, tr("List"))], value: $asList)
            SortlessMenu(options: CalendarSource.allCases.map { ($0, CalendarNames.shown($0.label)) }, value: $calendar.source)
            PillPicker(counted: [(ReleaseFilter.Kind.all, tr("All"), calendar.count(.all)), (.movie, tr("Movies"), calendar.count(.movie)), (.tv, tr("Shows"), calendar.count(.tv)), (.anime, tr("Anime"), calendar.count(.anime))], value: $calendar.kind)
            if calendar.source == .anime { PillPicker([(false, tr("Sub")), (true, tr("DUB"))], value: $calendar.dubbed).transition(.opacity) }
            if calendar.source != .library {
                Button(tr("Watchlist only")) { withAnimation(Motion.quick) { calendar.onlySaved.toggle() } }.buttonStyle(PillButton(on: calendar.onlySaved, large: true)).transition(.opacity)
            }
            if !asList { Button(tr("Start week on Monday")) { withAnimation(Motion.quick) { monday.toggle() } }.buttonStyle(PillButton(on: monday, large: true)).transition(.opacity) }
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: calendar.source)
        .onChange(of: calendar.source) { _, s in model.change("calendarSource", .string(s.rawValue)) }
    }

    // MARK: Days

    @ViewBuilder private func page(_ month: ReleaseMonth) -> some View {
        if case .failed(let why) = calendar.state, calendar.releases.isEmpty {
            failure(why)
        } else if asList {
            list(month)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                grid(month)
                if calendar.state == .ready, calendar.shown.isEmpty { Text(emptyWords).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset).transition(.opacity) }
            }
        }
    }

    private var emptyWords: String {
        calendar.source == .library && session.library.saved.isEmpty ? tr("Save shows and films to your library and their dates show up here.") : tr("Nothing comes out this month for what you picked.")
    }

    @ViewBuilder private func failure(_ why: BrowseFailure) -> some View {
        if why == .refused(401), calendar.source == .trakt || calendar.source == .simkl || calendar.source == .anticipated {
            PageNote(symbol: "person.crop.circle.badge.questionmark", title: tr("Sign in first"), text: tr("This list comes from an account you haven't connected. Connect it in Settings."))
        } else { FailureNote(why: why, model: model) { Task { await calendar.load(again: true) } } }
    }

    private func grid(_ month: ReleaseMonth) -> some View {
        let gap: CGFloat = 6, w = ((viewport.width - Theme.pageInset * 2 - gap * 6) / 7).rounded(.down)
        let weeks = month.days.count / 7
        // The month fills the window when it can, so all of it is in view.
        let h = max(118, min(170, (viewport.height - 64 - 41 - 22 - 36 - 24 - 30 - 48) / CGFloat(max(weeks, 1)) - gap)).rounded(.down)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: gap) {
                ForEach(Array(Days.weekdays(mondayFirst: monday).enumerated()), id: \.offset) { _, d in Text(d).font(Typeface.small).foregroundStyle(Theme.inkSubtle).frame(width: w, alignment: .leading).padding(.leading, 0) }
            }
            .frame(height: 22)
            VStack(spacing: gap) {
                ForEach(0..<weeks, id: \.self) { week in
                    HStack(spacing: gap) {
                        ForEach(month.days[(week * 7)..<(week * 7 + 7)]) { d in
                            CardButton(id: CardID(row: "month", item: d.date), nav: nav, press: { rect in pressed(d, rect) }) { lit in
                                DayCell(day: d, width: w, height: h, lit: lit, loading: calendar.state == .loading && calendar.releases.isEmpty)
                            }
                            .disabled(d.releases.isEmpty)
                            .popover(isPresented: Binding(get: { day == d.date }, set: { if !$0, day == d.date { day = nil } }), arrowEdge: .trailing) {
                                DayList(day: d, session: session) { r in day = nil; open(r, nil) }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("month")
    }

    private func pressed(_ d: ReleaseMonth.Day, _ rect: CGRect?) {
        if d.releases.count == 1 { open(d.releases[0], nil) } else if !d.releases.isEmpty { day = d.date }
    }

    private func open(_ r: Release, _ rect: CGRect?) {
        model.open(TitleRef(r.title), from: rect.map { PageOrigin(rect: $0, art: r.title.poster) })
    }

    @ViewBuilder private func list(_ month: ReleaseMonth) -> some View {
        let days = month.busy()
        if days.isEmpty {
            if calendar.state == .loading {
                VStack(alignment: .leading, spacing: 12) { ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.elevated.opacity(0.45)).frame(height: 96) } }
                    .padding(.horizontal, Theme.pageInset).padding(.top, 36)
            } else { PageNote(symbol: "calendar", title: tr("A quiet month"), text: emptyWords) }
        } else {
            LazyVStack(alignment: .leading, spacing: 30) {
                ForEach(days) { d in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(Days.weekday(d.date) ?? d.date).font(Typeface.heading).foregroundStyle(Theme.ink)
                            if d.isToday { Text(tr("Today")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted) }
                        }
                        .padding(.bottom, 4)
                        ForEach(d.releases) { r in
                            CardButton(id: CardID(row: d.date, item: r.id), nav: nav, press: { rect in
                                open(r, rect.map { CGRect(x: Words.current.language == "ar" ? $0.maxX - 14 - 56 : $0.minX + 14, y: $0.minY + 8, width: 56, height: 84) })
                            }) { lit in ReleaseRow(release: r, lit: lit, saved: session.isSaved(TitleRef(r.title))) }
                                .contextMenu { TitleMenu(model: model, session: session, title: TitleRef(r.title)) }
                                .padding(.horizontal, -14)
                        }
                    }
                    .id(d.date)
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }
}

enum CalendarNames {
    static func shown(_ s: String) -> String { Words.current.text(s) }
    static let keys = [trKey("My library"), trKey("All upcoming"), trKey("My Trakt"), trKey("Trakt anticipated"), trKey("My Simkl"), trKey("Simkl premieres"), trKey("Custom")]
}

/// A day of the month: its number, the first two that come out, and how many more.
private struct DayCell: View {
    let day: ReleaseMonth.Day
    let width: CGFloat
    let height: CGFloat
    let lit: Bool
    let loading: Bool

    /// Too narrow for a name: posters alone, side by side.
    private var narrow: Bool { width < 112 }

    var body: some View {
        let shown = Array(day.releases.prefix(narrow ? 2 : height > 150 ? 3 : 2)), more = day.releases.count - shown.count
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(verbatim: "\(day.day)")
                    .font(.system(size: 13, weight: day.isToday ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(day.isToday ? Color.black : day.inMonth ? Theme.ink : Theme.inkSubtle)
                    .frame(minWidth: 24, minHeight: 24)
                    .background { if day.isToday { Circle().fill(Theme.ink) } }
                Spacer(minLength: 0)
                if more > 0 { Text(narrow ? "+\(more)" : tr("+{n} more", ["n": more])).font(Typeface.caption).foregroundStyle(Theme.inkSubtle).lineLimit(1) }
            }
            .padding(.leading, day.isToday ? -2 : 0)
            if narrow {
                HStack(spacing: 6) { ForEach(shown) { r in let w = min((width - 24) / 2, 40); RemoteImage(r.title.poster, width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.raised).clipShape(.rect(cornerRadius: 5)) } }
            } else { ForEach(shown) { r in
                HStack(spacing: 7) {
                    RemoteImage(r.title.poster, width: 22, height: 33).frame(width: 22, height: 33).background(Theme.raised).clipShape(.rect(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.title.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.ink)
                        if let n = ReleaseRow.short(r) { Text(n).font(.system(size: 10.5)).foregroundStyle(Theme.inkMuted) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .transition(.opacity)
            } }
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(lit && !day.releases.isEmpty ? Theme.raised : day.inMonth ? Theme.surface : Theme.surface.opacity(0.4)))
        .opacity(day.inMonth || !day.releases.isEmpty ? 1 : 0.7)
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(([Days.weekday(day.date) ?? day.date] + day.releases.map(\.label)).joined(separator: ", "))
    }
}

/// Everything of one day, beside it.
private struct DayList: View {
    let day: ReleaseMonth.Day
    let session: BrowseSession
    let open: (Release) -> Void
    @State private var at = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Days.weekday(day.date) ?? day.date).font(Typeface.heading).foregroundStyle(Theme.ink).padding(.horizontal, 14)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(day.releases.enumerated()), id: \.element.id) { i, r in
                            Button { open(r) } label: { ReleaseRow(release: r, lit: at == i, saved: session.isSaved(TitleRef(r.title))) }
                                .buttonStyle(.plain)
                                .onHover { if $0 { at = i } }
                                .id(i)
                        }
                    }
                }
                .onChange(of: at) { _, n in withAnimation(Motion.quick) { proxy.scrollTo(n) } }
            }
            .frame(height: min(CGFloat(day.releases.count) * 102, 440))
        }
        .padding(.vertical, 16)
        .frame(width: 400)
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { at = min(at + 1, day.releases.count - 1); return .handled }
        .onKeyPress(.upArrow) { at = max(at - 1, 0); return .handled }
        .onKeyPress(.return) { open(day.releases[at]); return .handled }
        .preferredColorScheme(.dark)
    }
}

private struct ReleaseRow: View {
    let release: Release
    let lit: Bool
    let saved: Bool

    /// "S1 E2 · 21:00"
    static func short(_ r: Release) -> String? {
        let n = r.episode.map { e in r.number?.hasPrefix("E") == true ? tr("Episode {n}", ["n": e.episode]) : tr("S{s} E{e}", ["s": e.season, "e": e.episode]) } ?? (r.premiere ? tr("Premiere") : r.isMovie ? tr("Movie") : nil)
        let s = [n, r.at.map(Days.time)].compactMap { $0 }.joined(separator: " · ")
        return s.isEmpty ? nil : s
    }

    var body: some View {
        HStack(spacing: 16) {
            RemoteImage(release.title.poster, width: 56, height: 84).frame(width: 56, height: 84).background(Theme.elevated).clipShape(.rect(cornerRadius: 7))
                .lift(lit, width: 130)
            VStack(alignment: .leading, spacing: 4) {
                Text(release.title.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                if let s = Self.short(release) { Text(s).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                if let e = release.episodeTitle { Text(e).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if saved { Image(systemName: "bookmark.fill").font(.system(size: 11)).foregroundStyle(Theme.inkSubtle).accessibilityLabel(tr("In your library")) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.raised.opacity(lit ? 0.6 : 0)))
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .contentShape(Rectangle())
    }
}

/// One of a list that always has one picked, without the arrows of a sort.
struct SortlessMenu<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var value: Value
    var body: some View { SortMenu(options: options, value: $value, symbol: nil) }
}
