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
    @ObservationIgnored private var settings: JSON.Object?
    @ObservationIgnored private var filtering: Task<Void, Never>?

    init(_ session: BrowseSession) {
        self.session = session
        settings = session.settings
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
                async let trakt = session.trackers.live(session.profile.syncId, .trakt)
                async let simkl = session.trackers.live(session.profile.syncId, .simkl)
                calendar = ReleaseCalendar(browsing: session.browsing, settings: settings, trakt: await trakt, simkl: await simkl, appVersion: AppModel.version)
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

    /// The custom calendar's filters changed: what it had is asked for anew, what stands there staying until then.
    func chosen(_ settings: JSON.Object?) {
        self.settings = settings
        calendar = nil
        kept = kept.filter { !$0.key.hasPrefix("custom|") }
        guard source == .custom else { return }
        filtering?.cancel()
        filtering = Task {
            // Several in a row are one question.
            guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
            await load(again: true)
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
    @AppStorage("calendarFilters") private var keepsFilters = true
    /// Whether the filters were asked for over the month, where there is no room beside it.
    @State private var overFilters = false
    @State private var whole: CGFloat = 0
    /// Which of the two the keyboard is in, where both stand side by side.
    @State private var keysInPanel = false
    @State private var nav = CardNav()
    @State private var peek = CalendarPeek()
    @State private var viewport: CGSize = .zero
    @State private var day: String?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, session: BrowseSession) {
        self.model = model; self.session = session
        calendar = session.calendar
    }

    private var monday: Bool { model.flag("weekStartsMonday") }
    private var large: Bool { model.setting("calendarPosterSize")?.string == "large" }
    private var filters: CalendarChoices { CalendarChoices(settings: model.settings) }
    private var beside: Bool { whole >= 1120 }
    private var showsFilters: Bool { calendar.source == .custom && whole > 0 && (beside ? keepsFilters : overFilters) }

    private func filter(_ on: Bool) {
        withAnimation(Motion.pick(on ? Motion.open : Motion.close, reduce: reduceMotion)) { if beside { keepsFilters = on } else { overFilters = on } }
        if !on { leavePanel() }
    }

    private func leavePanel() { keysInPanel = false; focused = true }

    /// Everything in the anime calendar is anime.
    private var marks: Bool { calendar.source != .anime }

    private var month: ReleaseMonth { ReleaseMonth(year: calendar.year, month: calendar.month, releases: calendar.shown, mondayFirst: monday, clock: session.browsing.clock) }

    var body: some View {
        HStack(spacing: 0) {
            pages.onHover { if $0 { keysInPanel = false } }
            if showsFilters, beside { panel }
        }
        .overlay {
            if showsFilters, !beside {
                Color.black.opacity(0.45).contentShape(Rectangle()).onTapGesture { filter(false) }.transition(.opacity)
            }
        }
        .overlay(alignment: .trailing) { if showsFilters, !beside { panel.shadow(color: .black.opacity(0.5), radius: 30) } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { whole = $0 }
        .onChange(of: model.settings?["customCalendar"]) { calendar.chosen(model.settings) }
    }

    private var panel: some View {
        CalendarFilters(model: model, session: session, results: calendar.shown.count, active: model.pages.isEmpty && (keysInPanel || !beside), leave: beside ? leavePanel : { filter(false) }) { filter(false) }
            .onHover { if $0 { keysInPanel = true } }
            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
    }

    @ViewBuilder private var pages: some View {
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
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty && day == nil && !(showsFilters && (keysInPanel || !beside)), model: model)
        .overlay { CalendarPeekLayer(peek: peek, large: large, marks: marks) }
        .onScrollPhaseChange { _, now in if now != .idle { peek.close() } }
        .onChange(of: day) { peek.close() }
        .onChange(of: model.pages.isEmpty) { peek.close() }
        .onChange(of: calendar.key) { peek.close() }
        .onAppear { nav.lines = lines; model.extras.reminders.clearUnseen() }
        .task(id: calendar.key) { await calendar.load() }
    }

    private func lines() -> [CardNav.Line] {
        (calendar.source == .custom ? [.init(row: "filters", items: ["filters"])] : []) + (asList ? month.busy().map { .init(row: $0.date, items: $0.releases.map(\.id), columns: 1) }
            : [.init(row: "month", items: month.days.map(\.date), columns: 7)])
    }

    // MARK: The top

    private var head: some View {
        PageHeading(title: Days.month(calendar.year, calendar.month)) {
            HStack(spacing: 8) {
                if !calendar.isNow { Button(tr("Today"), action: calendar.today).buttonStyle(PillButton(large: true)).transition(.opacity) }
                options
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

    private var options: some View {
        PanelMenu {
            Toggle(tr("Start week on Monday"), isOn: Binding(get: { monday }, set: { on in withAnimation(Motion.quick) { model.change("weekStartsMonday", .bool(on)) } }))
            Section(tr("Poster size")) {
                ForEach([false, true], id: \.self) { on in
                    PanelChoice(on ? tr("Large") : tr("Default"), on: large == on) { withAnimation(Motion.quick) { model.change("calendarPosterSize", .string(on ? "large" : "default")) } }
                }
            }
        } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 8) }
            .buttonStyle(PillButton(large: true)).fixedSize()
            .help(tr("Options")).accessibilityLabel(tr("Options"))
    }

    private var controls: some View {
        FlowLine(spacing: 12) {
            PillPicker([(false, tr("Month")), (true, tr("List"))], value: $asList)
            SourceMenu(value: $calendar.source)
            PillPicker(counted: [(ReleaseFilter.Kind.all, tr("All"), calendar.count(.all)), (.movie, tr("Movies"), calendar.count(.movie)), (.tv, tr("Shows"), calendar.count(.tv)), (.anime, tr("Anime"), calendar.count(.anime))], value: $calendar.kind)
            if calendar.source == .anime { PillPicker([(false, tr("Sub")), (true, tr("DUB"))], value: $calendar.dubbed).transition(.opacity) }
            if calendar.source != .library {
                Button(tr("Watchlist only")) { withAnimation(Motion.quick) { calendar.onlySaved.toggle() } }.buttonStyle(PillButton(on: calendar.onlySaved, large: true)).transition(.opacity)
            }
            if calendar.source == .custom { filtersButton.transition(.opacity) }
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: calendar.source)
        .onChange(of: calendar.source) { _, s in model.change("calendarSource", .string(s.rawValue)) }
    }

    private var filtersButton: some View {
        let id = CardID(row: "filters", item: "filters"), count = filters.active
        // By key it leads into the panel, by pointer it opens and closes it.
        let _ = nav.pressing(id) { if !showsFilters { filter(true) }; keysInPanel = true }
        return Button { let on = !showsFilters; filter(on); keysInPanel = on } label: {
            HStack(spacing: 7) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 12, weight: .semibold))
                Text(tr("Filters"))
                if count > 0 { Text(verbatim: "\(count)").monospacedDigit().opacity(0.6).contentTransition(.numericText()) }
            }
        }
        .buttonStyle(PillButton(on: showsFilters, large: true, lit: nav.lit(id).on))
        .id(id.key)
    }

    // MARK: Days

    @ViewBuilder private func page(_ month: ReleaseMonth) -> some View {
        if case .failed(let why) = calendar.state, calendar.releases.isEmpty {
            failure(why)
        } else if asList {
            list(month)
        } else if calendar.state == .ready, calendar.shown.isEmpty { quiet } else { grid(month).transition(.opacity) }
    }

    private var quiet: some View { QuietMonth(calendar: calendar, nothingSaved: session.library.saved.isEmpty) }

    @ViewBuilder private func failure(_ why: BrowseFailure) -> some View {
        if why == .refused(401), calendar.source == .trakt || calendar.source == .simkl || calendar.source == .anticipated {
            PageNote(symbol: "person.crop.circle.badge.questionmark", title: tr("Sign in first"), text: tr("This list comes from an account you haven't connected. Connect it in Settings."), action: (tr("Open settings"), { model.openSettings(page: "trackers") }))
        } else if why == .noKey {
            PageNote(symbol: "key", title: calendar.source == .all ? tr("All upcoming needs a TMDB key") : tr("This page needs a TMDB key"),
                     text: calendar.source == .all ? tr("TMDB powers the firehose of every release this month. The free tier covers it. About 60 seconds to set up. Switch to My Library if you'd rather only see what you've saved.") : tr("It is free. Add one in Settings."),
                     action: (tr("Open settings"), { model.openSettings(page: "advanced", tab: "metadata") }))
        } else { FailureNote(why: why, model: model) { Task { await calendar.load(again: true) } } }
    }

    private func grid(_ month: ReleaseMonth) -> some View {
        let gap: CGFloat = 6, w = ((viewport.width - Theme.pageInset * 2 - gap * 6) / 7).rounded(.down)
        let weeks = month.days.count / 7
        // The month fills the window when it can, so all of it is in view.
        let h = max(large ? 136 : 118, min(large ? 190 : 170, (viewport.height - 64 - 41 - 22 - 36 - 24 - 30 - 48) / CGFloat(max(weeks, 1)) - gap)).rounded(.down)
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
                                DayCell(day: d, width: w, height: h, lit: lit, large: large, marks: marks, loading: calendar.state == .loading && calendar.releases.isEmpty, peek: peek) { open($0, nil) }
                            }
                            .disabled(d.releases.isEmpty)
                            .panelPopover(isPresented: Binding(get: { day == d.date }, set: { if !$0, day == d.date { day = nil } }), beside: true) {
                                DayList(day: d, session: session, large: large, marks: marks) { r in day = nil; open(r, nil) }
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
        peek.close()
        model.open(TitleRef(r.title), at: r.episode, from: rect.map { PageOrigin(rect: $0, art: r.title.poster) })
    }

    @ViewBuilder private func list(_ month: ReleaseMonth) -> some View {
        let days = month.busy()
        if days.isEmpty {
            if calendar.state == .loading {
                VStack(alignment: .leading, spacing: 12) { ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.elevated.opacity(0.45)).frame(height: 96) } }
                    .padding(.horizontal, Theme.pageInset).padding(.top, 36)
            } else { quiet }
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
                                open(r, rect.map { CGRect(x: Words.current.language == "ar" ? $0.maxX - 14 - ReleaseRow.poster(large) : $0.minX + 14, y: $0.minY + 8, width: ReleaseRow.poster(large), height: ReleaseRow.poster(large) * 1.5) })
                            }) { lit in ReleaseRow(release: r, lit: lit, saved: session.isSaved(TitleRef(r.title)), large: large, marks: marks) }
                                .panelMenu { TitleMenu(model: model, session: session, title: TitleRef(r.title)) }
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
    let large: Bool
    let marks: Bool
    let loading: Bool
    let peek: CalendarPeek
    let open: (Release) -> Void

    /// Too narrow for a name: posters alone, side by side.
    private var narrow: Bool { width < 112 }

    var body: some View {
        let shown = Array(day.releases.prefix(narrow ? 2 : height > (large ? 183 : 150) ? 3 : 2)), more = day.releases.count - shown.count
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
                HStack(spacing: 6) { ForEach(shown) { r in
                    let w = min((width - 24) / 2, large ? 52 : 40)
                    DayEntry(release: r, peek: peek, reach: 2) { open(r) } label: {
                        CardPicture(r.title.poster, width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.raised).clipShape(.rect(cornerRadius: 5))
                            .overlay(alignment: .bottomTrailing) { if marks { KindMark(release: r, short: true).padding(3).background(.black.opacity(0.6), in: .circle).padding(2) } }
                    }
                } }
            } else { ForEach(shown) { r in
                DayEntry(release: r, peek: peek) { open(r) } label: {
                    HStack(spacing: 7) {
                        CardPicture(r.title.poster, width: large ? 28 : 22, height: large ? 42 : 33).frame(width: large ? 28 : 22, height: large ? 42 : 33).background(Theme.raised).clipShape(.rect(cornerRadius: 4))
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(r.title.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.ink)
                                Spacer(minLength: 0)
                                if marks { KindMark(release: r, short: width < 176) }
                            }
                            HStack(spacing: 0) {
                                if let n = ReleaseRow.short(r, says: !marks || width < 176) { Text(n).foregroundStyle(Theme.inkMuted) }
                                if let at = r.at, AiringIn.isAhead(at) { AiringIn(at: at) }
                            }
                            .font(.system(size: 10.5))
                        }
                        .lineLimit(1)
                    }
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

/// One of a day's entries: a button of its own, which lights up and tells about itself when pointed at.
private struct DayEntry<Label: View>: View {
    let release: Release
    let peek: CalendarPeek
    var reach: CGFloat = 4
    let open: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var over = false
    @State private var place = Place()

    /// Where it stands, read only when its card is wanted.
    private final class Place { var rect: CGRect? }

    var body: some View {
        let live = over
        Button(action: open) { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .background { RoundedRectangle(cornerRadius: 7).fill(Theme.fillHover.opacity(over ? 1 : 0)).padding(-reach) }
            .onGeometryChange(for: CGRect?.self) { live ? $0.frame(in: .global) : nil } action: { place.rect = $0 }
            .onHover { on in
                over = on
                if on { peek.enter(release) { place.rect } } else { peek.leave() }
            }
            .animation(Motion.quick, value: over)
    }
}

/// Everything of one day, beside it.
private struct DayList: View {
    let day: ReleaseMonth.Day
    let session: BrowseSession
    let large: Bool
    let marks: Bool
    let open: (Release) -> Void
    @State private var at = 0
    @State private var tall: CGFloat = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Days.weekday(day.date) ?? day.date).font(Typeface.heading).foregroundStyle(Theme.ink).padding(.horizontal, 20)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(day.releases.enumerated()), id: \.element.id) { i, r in
                            Button { open(r) } label: { ReleaseRow(release: r, lit: at == i, saved: session.isSaved(TitleRef(r.title)), large: large, marks: marks) }
                                .buttonStyle(.plain)
                                .onHover { if $0 { at = i } }
                                .id(i)
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                }
                .onChange(of: at) { _, n in withAnimation(Motion.quick) { proxy.scrollTo(n) } }
            }
            .frame(height: min(max(tall, CGFloat(day.releases.count) * (ReleaseRow.poster(large) * 1.5 + 18) + 6), 460))
        }
        .padding(.top, 16)
        .frame(width: 440)
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { at = min(at + 1, day.releases.count - 1); return .handled }
        .onKeyPress(.upArrow) { at = max(at - 1, 0); return .handled }
        .onKeyPress(.return) { open(day.releases[at]); return .handled }
        .preferredColorScheme(.dark)
    }
}

struct ReleaseRow: View {
    let release: Release
    let lit: Bool
    let saved: Bool
    let large: Bool
    var marks = true

    static func poster(_ large: Bool) -> CGFloat { large ? 78 : 56 }

    /// "S1 E2", "Premiere"
    static func number(_ r: Release) -> String? {
        r.episode.map { e in r.number?.hasPrefix("E") == true ? tr("Episode {n}", ["n": e.episode]) : tr("S{s} E{e}", ["s": e.season, "e": e.episode]) } ?? (r.premiere ? tr("Premiere") : nil)
    }

    /// "S1 E2 · 21:00"; `says` that a film is one, where no mark does.
    static func short(_ r: Release, says: Bool) -> String? {
        let n = number(r) ?? (says && r.isMovie ? tr("Movie") : nil)
        let s = [n, r.at.map(Days.time)].compactMap { $0 }.joined(separator: " · ")
        return s.isEmpty ? nil : s
    }

    var body: some View {
        HStack(spacing: 16) {
            let w = Self.poster(large)
            CardPicture(release.title.poster, width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.elevated).clipShape(.rect(cornerRadius: 7))
                .lift(lit, width: 130)
            VStack(alignment: .leading, spacing: 4) {
                if marks || release.score != nil {
                    HStack(spacing: 8) { if marks { KindMark(release: release) }; ReleaseScore(release: release) }
                }
                Text(release.title.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 0) {
                    if let s = Self.short(release, says: !marks) { Text(s).foregroundStyle(Theme.inkMuted) }
                    if let at = release.at, AiringIn.isAhead(at) { AiringIn(at: at) }
                }
                .font(Typeface.body)
                if let e = release.episodeTitle { Text(e).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
                if let story = release.title.description?.nilIfBlank { Text(story).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).lineLimit(2).frame(maxWidth: 720, alignment: .leading) }
            }
            .lineLimit(1).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if saved { Image(systemName: "bookmark.fill").font(.system(size: 11)).foregroundStyle(Theme.inkSubtle).accessibilityLabel(tr("In Watchlist")) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.raised.opacity(lit ? 0.6 : 0)))
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .contentShape(Rectangle())
    }
}
