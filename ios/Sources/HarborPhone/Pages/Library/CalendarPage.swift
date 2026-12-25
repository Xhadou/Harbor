import HarborKit
import SwiftUI

/// What comes out when: the month, and under it its days with what they bring.
struct CalendarPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let b = app.browse { Month(session: b, calendar: b.calendar).id(ObjectIdentifier(b)) } else { WaitingPage() }
    }
}

private struct Month: View {
    let session: BrowseSession
    @Bindable var calendar: CalendarModel
    /// The day that was pressed; nil: the whole month stands there.
    @State private var day: String?
    @State private var choosing = false
    @State private var reminders = false
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size

    private var monday: Bool { app.flag("weekStartsMonday") }

    var body: some View {
        let month = ReleaseMonth(year: calendar.year, month: calendar.month, releases: calendar.shown, mondayFirst: monday, clock: session.browsing.clock)
        // Two hands of words don't fit seven columns: with the largest the days alone say it.
        let grid = !size.isAccessibilitySize
        let days = CalendarDays.shown(month, day: day)
        List {
            VStack(spacing: 12) {
                head
                if grid { weeks(month) }
            }
            .plainLine(4, 10)
            if !Reach.shared.on, !calendar.releases.isEmpty { QuietLine(symbol: "wifi.slash", words: tr("You're offline")).plainLine() }
            if case .failed(let why) = calendar.state, calendar.releases.isEmpty { failure(why).frame(maxWidth: .infinity).frame(minHeight: 300).plainLine().transition(.opacity) }
            else if days.isEmpty, calendar.state == .loading { ForEach(0..<4, id: \.self) { _ in LineWaiting() }.plainLine().transition(.opacity) }
            else if days.isEmpty { quiet(month).plainLine().transition(.opacity) }
            else {
                ForEach(days) { d in
                    Section { ForEach(d.releases) { row($0).plainLine() } } header: {
                        ListHead(title: Days.weekday(d.date) ?? d.date) { if d.isToday { Text(tr("Today")) } }
                    }
                }
            }
        }
        .pageList()
        .animation(still ? Motion.reduced : Motion.open, value: days)
        .navigationTitle(Place.calendar.title).navigationBarTitleDisplayMode(.inline).navigationSubtitle(CalendarNames.shown(calendar.source.label))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(tr("Reminders"), systemImage: app.extras.reminders.all.isEmpty ? "bell" : "bell.badge") { reminders = true }
                options
            }
        }
        .refreshable { await calendar.load(again: true) }
        .task(id: calendar.key) { await calendar.load() }
        .onAppear { app.extras.reminders.clearUnseen() }
        .onChange(of: calendar.source) { _, s in app.change("calendarSource", .string(s.rawValue)); if s == .custom, CalendarChoices(settings: app.settings).active == 0 { choosing = true } }
        .onChange(of: calendar.key) { day = nil }
        .onChange(of: app.settings?["customCalendar"]) { calendar.chosen(app.settings) }
        .sheet(isPresented: $choosing) { CustomCalendarSheet(session: session).environment(app) }
        .sheet(isPresented: $reminders) { RemindersSheet().environment(app).says(app) }
        .sensoryFeedback(.selection, trigger: day)
    }

    // MARK: The month

    private var head: some View {
        // The largest text gives the month its own line, so its name isn't broken in two.
        let line = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return line {
            Text(Days.month(calendar.year, calendar.month)).font(.title2.bold()).foregroundStyle(Theme.ink).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                if !calendar.isNow { Button(tr("Today")) { calendar.today() }.font(.subheadline.weight(.semibold)).buttonStyle(.glass).transition(.opacity) }
                arrow("chevron.backward", tr("Previous month")) { calendar.go(-1) }
                arrow("chevron.forward", tr("Next month")) { calendar.go(1) }
            }
        }
        .animation(Motion.quick, value: calendar.isNow)
    }

    private func arrow(_ symbol: String, _ name: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityLabel(name)
    }

    private func weeks(_ month: ReleaseMonth) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) { ForEach(Array(Days.weekdays(mondayFirst: monday).enumerated()), id: \.offset) { Text($1).font(.caption2.weight(.medium)).foregroundStyle(Theme.inkSubtle).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity) } }.accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(CalendarDays.weeks(month)) { d in cell(d) }
            }
            .id("\(calendar.year)-\(calendar.month)")
            .transition(still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: calendar.forward ? 60 : -60)), removal: .opacity.combined(with: .offset(x: calendar.forward ? -60 : 60))))
        }
        .gesture(DragGesture(minimumDistance: 24).onEnded { g in
            guard abs(g.translation.width) > 50, abs(g.translation.width) > abs(g.translation.height) * 1.5 else { return }
            calendar.go((g.translation.width < 0) == !app.isRightToLeft ? 1 : -1)
        })
    }

    private func cell(_ d: ReleaseMonth.Day) -> some View {
        let on = day == d.date, busy = d.inMonth && !d.releases.isEmpty
        return Button { withAnimation(Motion.quick) { day = on ? nil : d.date } } label: {
            VStack(spacing: 3) {
                Text(verbatim: "\(d.day)").font(.callout.weight(d.isToday || on ? .bold : .regular)).monospacedDigit().foregroundStyle(on ? Color.black : busy || d.isToday ? Theme.ink : Theme.inkSubtle)
                    .frame(width: 32, height: 32).background { if on { Circle().fill(.white) } else if d.isToday { Circle().fill(Theme.elevated) } }
                Circle().fill(Theme.ink).frame(width: 5, height: 5).opacity(busy ? 1 : 0)
            }
            .frame(maxWidth: .infinity, minHeight: 46).contentShape(.rect)
        }
        .buttonStyle(.plain).allowsHitTesting(busy).opacity(d.inMonth ? 1 : 0)
        .accessibilityLabel(Days.weekday(d.date) ?? d.date).accessibilityValue(busy ? titleCount(d.releases.count) : "").accessibilityAddTraits(on ? .isSelected : []).accessibilityHidden(!d.inMonth)
    }

    // MARK: Its days

    private func row(_ r: Release) -> some View {
        let t = TitleRef(r.title), kept = ReminderItem.known(t, app)
        return TitleRow(title: t, row: "calendar \(r.date)", line: TitleLine.joined([r.isMovie ? tr("Movie") : ReleaseNumber.shown(r) ?? tr("TV show"), r.at.map(Days.time), r.episodeTitle]), trailing: kept == nil ? nil : "bell.fill") {
            if !r.isMovie { Divider(); ReminderItem(title: t) }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) { if !r.isMovie { ReminderItem(title: t).tint(Theme.elevated) } }
        .swipeActions(edge: .leading) {
            if !session.isKid {
                let on = session.isSaved(t)
                Button(on ? tr("Remove from watchlist") : tr("Add to watchlist"), systemImage: on ? "bookmark.slash" : "bookmark") { if on { app.takeOff(t) } else { app.save(t, true) } }.tint(Theme.elevated)
            }
        }
    }

    // MARK: What it is of

    private var options: some View {
        Menu(tr("Filter"), systemImage: "line.3.horizontal.decrease") {
            Picker(tr("Source"), selection: $calendar.source.animation(Motion.quick)) { ForEach(CalendarSource.allCases, id: \.self) { Text(CalendarNames.shown($0.label)).tag($0) } }.pickerStyle(.menu)
            if calendar.source == .custom { Button(tr("Filters"), systemImage: "slider.horizontal.3") { choosing = true } }
            Picker(tr("Type"), selection: $calendar.kind.animation(Motion.quick)) {
                Text(tr("All")).tag(ReleaseFilter.Kind.all); Text(tr("Movies")).tag(ReleaseFilter.Kind.movie); Text(tr("Shows")).tag(ReleaseFilter.Kind.tv)
                if app.places.contains(.anime) { Text(tr("Anime")).tag(ReleaseFilter.Kind.anime) }
            }
            Section {
                if calendar.source == .anime { Toggle(tr("DUB"), isOn: $calendar.dubbed.animation(Motion.quick)) }
                if calendar.source != .library { Toggle(tr("Watchlist only"), isOn: $calendar.onlySaved.animation(Motion.quick)) }
                Toggle(tr("Start week on Monday"), isOn: Binding { monday } set: { on in withAnimation(Motion.quick) { app.change("weekStartsMonday", .bool(on)) } })
            }
        }
        .menuOrder(.fixed)
    }

    @ViewBuilder private func quiet(_ month: ReleaseMonth) -> some View {
        let w = CalendarWords.quiet(calendar, nothingSaved: session.library.saved.isEmpty)
        Nothing(symbol: "calendar", title: w.0, text: w.1, action: calendar.source == .library ? CalendarNames.shown(CalendarSource.all.label) : nil) { withAnimation(Motion.quick) { calendar.source = .all } }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private func failure(_ why: BrowseFailure) -> some View {
        if why == .refused(401), [.trakt, .simkl, .anticipated].contains(calendar.source) {
            Nothing(symbol: "person.crop.circle.badge.questionmark", title: tr("Sign in first"), text: tr("This list comes from an account you haven't connected. Connect it in Settings."), action: app.canOpenSettings ? tr("Open Settings") : nil) { app.openSettings(page: "trackers") }
        } else { ListFailure(why: why) { Task { await calendar.load(again: true) } } }
    }
}

enum CalendarDays {
    /// The weeks the month is in: the last of the six is often all of the next.
    static func weeks(_ m: ReleaseMonth) -> [ReleaseMonth.Day] {
        stride(from: 0, to: m.days.count, by: 7).map { Array(m.days[$0..<min($0 + 7, m.days.count)]) }.filter { $0.contains(where: \.inMonth) }.flatMap(\.self)
    }

    /// The days under the month: the one that was pressed, or all that bring something, from today on where this month has more to come.
    static func shown(_ m: ReleaseMonth, day: String?) -> [ReleaseMonth.Day] {
        let all = m.busy()
        if let day, let d = all.first(where: { $0.date == day }) { return [d] }
        let next = m.busy(upcoming: true)
        return next.isEmpty ? all : next
    }
}

@MainActor
enum ReleaseNumber {
    /// "S1 E2", "Episode 5", "Premiere"
    static func shown(_ r: Release) -> String? {
        r.episode.map { e in r.number?.hasPrefix("E") == true ? tr("Episode {n}", ["n": e.episode]) : tr("S{s} E{e}", ["s": e.season, "e": e.episode]) } ?? (r.premiere ? tr("Premiere") : nil)
    }
}

/// What the custom calendar is made of.
private struct CustomCalendarSheet: View {
    let session: BrowseSession
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private func flip(_ change: (inout CalendarChoices) -> Void) {
        var c = CalendarChoices(settings: app.settings)
        change(&c)
        app.change("customCalendar", .object(c.json))
    }

    var body: some View {
        let c = CalendarChoices(settings: app.settings)
        NavigationStack {
            Form {
                Section(tr("Type")) {
                    line(tr("Movies"), c.shows(.movie)) { $0.toggle(CalendarChoices.Kind.movie) }
                    line(tr("Shows"), c.shows(.tv)) { $0.toggle(CalendarChoices.Kind.tv) }
                    if app.places.contains(.anime) { line(tr("Anime"), c.shows(.anime)) { $0.toggle(CalendarChoices.Kind.anime) } }
                }
                Section {
                    group(tr("Genres"), c.count(.genres)) { ForEach(CalendarChoices.genres) { g in line(GenreNames.shown(g.name), c.has(g)) { $0.toggle(g) } } }
                    group(tr("Services"), c.count(.services)) { ForEach(CalendarChoices.services) { s in line(s.name, c.has(service: s.number)) { $0.toggle(service: s) } } }
                    group(tr("Countries"), c.count(.countries)) { ForEach(CalendarChoices.countries) { n in line(TileList.countryName(n.id, n.name), c.has(country: n.id)) { $0.toggle(country: n.id) } } }
                }
                if session.lists.connected.contains(.trakt) {
                    Section(Tracker.trakt.label) {
                        line(CalendarNames.shown(CalendarSource.anticipated.label), c.has(CalendarChoices.Trakt.anticipated)) { $0.toggle(CalendarChoices.Trakt.anticipated) }
                        line(tr("Watchlist"), c.has(CalendarChoices.Trakt.watchlist)) { $0.toggle(CalendarChoices.Trakt.watchlist) }
                    }
                }
            }
            .navigationTitle(tr("Filters")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), systemImage: "checkmark") { dismiss() }.tint(.white).foregroundStyle(.black) } }
        }
        .task { await session.lists.connect() }
        .presentationBackground(Theme.surface).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).preferredColorScheme(.dark)
    }

    private func group(_ name: String, _ n: Int, @ViewBuilder _ lines: @escaping () -> some View) -> some View {
        NavigationLink { Form { lines() }.navigationTitle(name).navigationBarTitleDisplayMode(.inline) } label: { LabeledContent(name, value: n == 0 ? tr("All") : "\(n)") }
    }

    private func line(_ name: String, _ on: Bool, _ change: @escaping (inout CalendarChoices) -> Void) -> some View {
        Button { flip(change) } label: { HStack { Text(verbatim: name).foregroundStyle(Theme.ink); Spacer(); if on { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.ink) } }.contentShape(.rect) }
            .accessibilityAddTraits(on ? .isSelected : []).sensoryFeedback(.selection, trigger: on)
    }
}
