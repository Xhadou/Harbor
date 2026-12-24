import HarborKit
import SwiftUI

/// Sports (views/sports.tsx): what is on for the viewer, what is live, the schedule, every sport there is, and the events worth a look.
struct SportsPage: View {
    let model: AppModel
    let desk: SportsDesk

    var body: some View {
        ZStack {
            if desk.consent == .accepted {
                if let s = desk.model { SportsHub(model: model, sports: s).id(s.profile.syncId).transition(.opacity) }
            } else if desk.consent == .unknown { SportsNotice(model: model, desk: desk).transition(.opacity) }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

/// For somebody without channels: scores need none, a match does (no-provider-note.tsx).
private struct ProviderNote: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "tv").font(.system(size: 15)).foregroundStyle(Theme.inkMuted)
            Text(tr("Scores, schedules and standings work without a provider. Harbor does not supply streams, so watching a game needs your own Live TV, M3U or Xtream source."))
                .font(Typeface.small).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(tr("Set up Live TV")) { model.goTo(.live) }.buttonStyle(PillButton())
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(Theme.fillWell, in: .rect(cornerRadius: 12))
        .padding(.horizontal, Theme.pageInset)
    }
}

private struct SportsHub: View {
    let model: AppModel
    @Bindable var sports: SportsModel
    @State private var nav = CardNav()
    @State private var size: CGSize = .zero
    @State private var filter = BoardFilter()
    @State private var explore = ExploreState()
    @State private var hot = HotFilter()
    @State private var arena = ArenaFilter()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { model.pages.isEmpty && !searching && !model.center.isOpen && !sports.choosesDay && !sports.personalizing }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("top")
                    header
                    if size.width > 0 {
                        let sizes = CardSizes(width: size.width, windowWidth: windowWidth)
                        content(sizes).id(sports.tab).transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
                        footer
                    }
                }
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .quiets(nav)
            .onChange(of: sports.tab) { nav.set(nil); proxy.scrollTo("top", anchor: .top) }
            .onChange(of: sports.group) { filter.sport = "all"; filter.league = "all" }
        }
        // Measured on a frame that can shrink: a scroll view is never narrower than what it holds.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: sports.tab)
        .cardKeys(nav, focused: $focused, when: active, model: model)
        .sheet(isPresented: $sports.personalizing) { SportsSetup(sports: sports, room: CGSize(width: windowWidth, height: size.height)).panelHost() }
        .onAppear { sports.appear(); nav.lines = lines }
        .onDisappear { sports.disappear() }
        // What the lines are made of changes with the page.
        .onChange(of: Marks(tab: sports.tab, group: sports.group, filter: filter, explore: explore, hot: hot, arena: arena, width: size.width), initial: true) { nav.lines = lines }
    }

    private struct Marks: Equatable { var tab: SportsModel.Tab, group: String, filter: BoardFilter, explore: ExploreState, hot: HotFilter, arena: ArenaFilter, width: CGFloat }

    private func lines() -> [CardNav.Line] {
        let s = sports.shown
        func row(_ id: String, _ g: [SportsGame]) -> CardNav.Line { .init(row: id, items: g.prefix(36).map(\.id)) }
        if isArena { return EsportsArena.lines(sports, arena, width: size.width) }
        switch sports.tab {
        case .home:
            let board = SportsBoardView.lines(sports, filter)
            return (s.heroes.isEmpty ? [] : [.init(row: SportsHero.row, items: ["open"]), row(SportsHero.picks, s.heroes.count > 1 ? s.heroes : [])])
                + [row("live", s.live), row("teams", s.following)] + (sports.day != sports.today ? board : []) + [row("coming", s.coming), row("esports", sports.rail), row("fights", showsFights ? s.fights : [])] + (sports.day == sports.today ? board : [])
        case .live: return SportsBoardView.lines(sports, filter) + [row("esports", rail)]
        case .schedule: return SportsBoardView.lines(sports, filter)
        case .explore: return SportsExplorer.lines(sports, explore, width: size.width)
        case .hot: return HotEventsView.lines(sports, hot, width: size.width)
        }
    }

    /// Esports has schedules of its own, shown their own way on the first page and in the schedule.
    private var isArena: Bool { sports.scope.group == "esports" && (sports.tab == .home || sports.tab == .schedule) }
    private var rail: [SportsGame] { sports.tab == .live ? sports.rail.filter(\.isLive) : sports.rail }
    private var showsFights: Bool { ["all", "combat", "boxing"].contains(sports.scope.group) }

    // MARK: Head

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeading(title: tr("Every game. Your game.")) {
                Button { sports.personalizing = true } label: { Label(tr("Personalize"), systemImage: "slider.horizontal.3") }.buttonStyle(PillButton(large: true))
            }
            HStack(spacing: 10) {
                ScrollView(.horizontal) {
                    PillPicker([(SportsModel.Tab.home, tr("For you")), (.live, tr("Live now")), (.schedule, tr("Schedule")), (.explore, tr("Explore sports")), (.hot, tr("Hot Events"))], value: Binding(get: { sports.tab }, set: { sports.show($0) }))
                }
                .scrollIndicators(.never)
                if windowWidth > 1100 {
                    Text(sports.busy ? tr("Updating schedules…") : sports.failures.isEmpty && !sports.stale ? tr("Up to date") : tr("Some schedules are unavailable")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1).fixedSize().contentTransition(.opacity).animation(Motion.quick, value: sports.busy)
                }
                Button(action: sports.refresh) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).rotationEffect(.degrees(sports.busy ? 360 : 0))
                        .animation(sports.busy && !reduceMotion ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: sports.busy)
                }
                .buttonStyle(PillButton(large: true)).help(tr("Refresh")).accessibilityLabel(tr("Refresh"))
            }
            .padding(.horizontal, Theme.pageInset)
            if !model.extras.sports.hasChannels { ProviderNote(model: model).transition(.opacity) }
            if sports.tab == .home || sports.tab == .schedule { filters.transition(.opacity) }
        }
        .padding(.bottom, 20)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 14) {
            PillLine(picked: sports.scope.group) {
                SportPill(label: tr("Your sports"), symbol: nil, on: sports.scope.group == "all") { sports.pick(sport: "all") }.id("all")
                ForEach(sports.sports) { g in SportPill(label: SportsWords.name(g), symbol: SportsWords.symbol(g.key), on: sports.scope.group == g.key) { sports.pick(sport: g.key) }.id(g.key) }
                SportPill(label: tr("All sports"), symbol: "chevron.forward", on: false) { sports.show(.explore) }
            }
            if sports.scope.group != "esports" { DayStrip(sports: sports) }
        }
        .animation(Motion.quick, value: sports.scope)
    }

    // MARK: Content

    @ViewBuilder private func content(_ sizes: CardSizes) -> some View {
        if isArena { EsportsArena(sports: sports, nav: nav, filter: $arena, searching: $searching, width: size.width, sizes: sizes).transition(.opacity) } else { tabs(sizes) }
    }

    @ViewBuilder private func tabs(_ sizes: CardSizes) -> some View {
        switch sports.tab {
        case .home: home(sizes)
        case .live:
            note
            SportsBoardView(sports: sports, nav: nav, title: tr("Live now"), filter: $filter, searching: $searching, width: size.width, liveOnly: true)
            esports(sizes).padding(.top, 36)
        case .schedule:
            note
            board
        case .explore: SportsExplorer(sports: sports, nav: nav, state: $explore, searching: $searching, width: size.width)
        case .hot: HotEventsView(sports: sports, nav: nav, filter: $hot, width: size.width)
        }
    }

    private var board: some View {
        SportsBoardView(sports: sports, nav: nav, title: Days.weekday(isoDay(sports.day)) ?? "", filter: $filter, searching: $searching, width: size.width)
    }

    private func home(_ sizes: CardSizes) -> some View {
        let s = sports.shown
        return VStack(alignment: .leading, spacing: 36) {
            if !s.heroes.isEmpty { SportsHero(sports: sports, games: s.heroes, nav: nav, width: size.width - Theme.pageInset * 2, still: !active).transition(.opacity) }
            else if sports.busy { RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.surface).frame(height: 320).padding(.horizontal, Theme.pageInset).accessibilityHidden(true) }
            note
            if sports.isNew { invitation }
            GameRow(sports: sports, nav: nav, id: "live", title: s.live.contains { $0.savedAt == nil } ? tr("Live now") : tr("Latest saved scores"), note: tr("The action happening across your sports."), games: s.live, sizes: sizes, first: true)
            GameRow(sports: sports, nav: nav, id: "teams", title: tr("Your teams"), games: s.following, sizes: sizes, first: true)
            if sports.day != sports.today { board }
            GameRow(sports: sports, nav: nav, id: "coming", title: tr("Coming up"), note: tr("Clear your calendar. These are worth a look."), games: s.coming, sizes: sizes)
            if let g = s.pitch { PitchSpotlight(sports: sports, game: g, width: size.width - Theme.pageInset * 2).id(g.id) }
            esports(sizes)
            if showsFights { GameRow(sports: sports, nav: nav, id: "fights", title: tr("Fight nights"), note: tr("The headline events. The full card. The next big matchup."), games: s.fights, sizes: sizes) }
            if sports.day == sports.today { board }
            if s.nothing, sports.scope.group != "esports" {
                PageNote(symbol: "calendar", title: sports.busy ? tr("Your sports are on their way") : tr("No events available for this selection"),
                         text: sports.busy ? tr("Browse sports or set up your favorites while schedules arrive.") : tr("Try another sport or date. Saved schedules will appear here when a feed is unavailable."),
                         action: (tr("Explore sports"), { sports.show(.explore) }))
            }
        }
    }

    private func esports(_ sizes: CardSizes) -> some View {
        GameRow(sports: sports, nav: nav, id: "esports", title: tr("Esports"), note: rail.allSatisfy { $0.state == .post } ? tr("Latest results") : nil, games: rail, sizes: sizes)
    }

    /// Something could not be had, and what is shown instead.
    @ViewBuilder private var note: some View {
        let failed = sports.failures
        if !sports.busy, sports.stale || !failed.isEmpty {
            HStack(spacing: 12) {
                let what = sports.tab == .live ? tr("Some live scores are unavailable.") : sports.stale ? tr("Showing saved schedules while feeds reconnect.") : tr("Some feeds did not respond. Available events are still shown.")
                let who = failed.prefix(3).joined(separator: ", ") + (failed.count > 3 ? " +\(failed.count - 3)" : "")
                Text(verbatim: [what, who].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineLimit(2)
                Spacer(minLength: 0)
                Button(tr("Retry"), action: sports.refresh).buttonStyle(PillButton())
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: 44)
            .background(Theme.fillWell, in: .rect(cornerRadius: Theme.cardRadius))
            .padding(.horizontal, Theme.pageInset).padding(.bottom, sports.tab == .home ? 0 : 20)
            .transition(.opacity)
        }
    }

    private var invitation: some View {
        HStack(spacing: 16) {
            Image(systemName: "star").font(.system(size: 20)).foregroundStyle(Theme.inkMuted)
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Less searching. More of your sport.")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(tr("Pick your sports, leagues and teams. We will bring them to the front.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 0)
            Button(tr("Make it yours")) { sports.personalizing = true }.buttonStyle(PillButton(on: true, large: true))
        }
        .padding(18)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
        .padding(.horizontal, Theme.pageInset)
        .transition(.opacity)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Schedules and scores: ESPN · TheSportsDB"))
            if !sports.esports.isEmpty { Text(tr("Scores and schedules: Riot Games · OpenDota · Bo3.gg · BLAST.tv")) }
            Text(tr("Coverage varies by league. Streams depend on your available sources."))
            Text(tr("Use only sources you are authorized to access. Harbor does not bypass subscriptions or access restrictions."))
        }
        .font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Theme.pageInset).padding(.top, 48)
    }
}

func isoDay(_ stamp: String) -> String { "\(stamp.prefix(4))-\(stamp.dropFirst(4).prefix(2))-\(stamp.suffix(2))" }

/// Two weeks around the picked day, today among them, and any other day from a calendar; the leagues beside it (date-bar.tsx).
private struct DayStrip: View {
    @Bindable var sports: SportsModel

    var body: some View {
        HStack(spacing: 10) {
            Button { sports.pick(day: sports.today) } label: { Text(tr("Today")) }.buttonStyle(PillButton(on: sports.day == sports.today, large: true)).help(tr("Jump to today"))
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 2) { ForEach(-7...7, id: \.self) { n in day(SportsDays.adding(n, to: sports.day)) } }
                }
                .scrollIndicators(.never)
                .onChange(of: sports.day, initial: true) { proxy.scrollTo(sports.day, anchor: .center) }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in proxy.scrollTo(sports.day, anchor: .center) }
            }
            Button { sports.choosesDay = true } label: { Image(systemName: "calendar") }.buttonStyle(PillButton(large: true)).help(tr("Choose date")).accessibilityLabel(tr("Choose date"))
                .panelPopover(isPresented: $sports.choosesDay) {
                    DatePicker("", selection: Binding(get: { Days.date(isoDay(sports.day)) ?? Date() }, set: { d in sports.choosesDay = false; sports.pick(day: SportsDays().stamp(Int(d.timeIntervalSince1970 * 1000))) }), displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().tint(Theme.ink).environment(\.locale, SportsWords.locale).padding(14)
                }
            let options = sports.scope.options
            if options.count > 1 {
                ChoiceMenu(title: tr("All leagues"), none: tr("All leagues"), options: options.map { ($0.key, SportsWords.name($0)) },
                           value: Binding(get: { sports.scope.league.isEmpty ? nil : sports.scope.league }, set: { sports.pick(league: $0 ?? "") }))
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private func day(_ d: String) -> some View {
        let on = d == sports.day, today = d == sports.today, noon = sports.days.start(of: d) + 12 * 3_600_000
        return Button { sports.pick(day: d) } label: {
            VStack(spacing: 2) {
                Text(verbatim: today ? tr("Today") : sports.days.format(noon, "EEE", SportsWords.locale)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(on ? Theme.ink : Theme.inkSubtle)
                Text(verbatim: sports.days.format(noon, "d", SportsWords.locale)).font(.system(size: on ? 19 : 16, weight: on || today ? .bold : .semibold)).monospacedDigit().foregroundStyle(on || today ? Theme.ink : Theme.inkMuted)
                Circle().fill(sports.shown.liveDays.contains(d) ? Theme.danger : .clear).frame(width: 4, height: 4)
            }
            .lineLimit(1).frame(width: 54, height: 52)
            .background(on ? Theme.fill : .clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(d)
        .accessibilityLabel(Days.weekday(isoDay(d)) ?? d).accessibilityAddTraits(on ? .isSelected : [])
        .animation(Motion.quick, value: on)
    }
}

/// Read once before Sports opens, on this Mac (access-gate.tsx, usage-notice.ts).
private struct SportsNotice: View {
    let model: AppModel
    let desk: SportsDesk
    @State private var agreed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(tr("Before you open Sports")).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink)
                Text(tr("Harbor is an open-source client. Sports displays third-party metadata; it does not host event broadcasts or operate a central index of sports streams.")).font(Typeface.lead).foregroundStyle(Theme.ink)
                SportsNoticeText()
                Toggle(isOn: $agreed) { Text(tr("I understand this notice and agree to use Sports only with sources and content I have permission to access.")).font(Typeface.body).foregroundStyle(Theme.ink) }
                    .toggleStyle(.checkbox).tint(Theme.inkMuted)
                HStack(spacing: 10) {
                    Button(tr("Agree and open Sports")) { desk.answer(.accepted) }.buttonStyle(PillButton(on: true, large: true)).disabled(!agreed).opacity(agreed ? 1 : 0.4)
                    Button(tr("Decline and hide Sports")) { desk.answer(.declined) }.buttonStyle(PillButton(large: true))
                }
                Text(tr("This choice applies to this device. You can hide Sports or show this notice again in Settings.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, Theme.pageInset).padding(.top, 72).padding(.bottom, 48)
            .frame(maxWidth: .infinity)
            .animation(Motion.quick, value: agreed)
        }
    }
}

struct SportsNoticeText: View {
    private static let parts = [
        (trKey("Metadata and local matching"), trKey("Schedules, scores, statistics and artwork come from third-party services. Channel suggestions compare this information with sources you configured in Live TV. A match does not verify availability or your right to watch.")),
        (trKey("Your sources, your permission"), trKey("Use only sources and content you have permission to access. Follow the provider's terms and applicable law. Harbor does not supply subscriptions or grant viewing, copying or redistribution rights. Do not use it to bypass paywalls, DRM or access restrictions.")),
        (trKey("External services and local storage"), trKey("Opening Sports requests metadata and artwork from external services and caches information on this device. Providers, embedded players and any web proxy used by the app may receive connection data. Their terms and privacy policies apply to their services.")),
    ]
    private static let details = [
        trKey("Official links and videos remain subject to the originating service's availability, regional restrictions and terms. Names and logos identify third parties and do not imply endorsement or affiliation."),
        trKey("Market data is optional and off by default. It is informational and does not enable trading in Harbor. Reminders send event details to Discord or Telegram only when you configure a destination and request a reminder."),
    ]
    private static let links = [
        (trKey("ESPN service terms"), "https://disneytermsofuse.com/english/"), (trKey("TheSportsDB terms"), "https://www.thesportsdb.com/docs_terms_of_use.php"), (trKey("YouTube terms"), "https://www.youtube.com/t/terms"),
    ]
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Self.parts, id: \.0) { p in
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr(p.0)).font(Typeface.heading).foregroundStyle(Theme.ink)
                    Text(tr(p.1)).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(2)
                }
            }
            Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                HStack(spacing: 6) { Text(tr("Services, privacy and source policies")); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0)) }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Self.details, id: \.self) { Text(tr($0)).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(2) }
                    HStack(spacing: 8) { ForEach(Self.links, id: \.1) { l in Button(tr(l.0)) { if let u = URL(string: l.1) { NSWorkspace.shared.open(u) } }.buttonStyle(PillButton()) } }
                }
                .transition(.opacity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
