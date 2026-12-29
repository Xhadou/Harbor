import HarborKit
import SwiftUI

/// What the viewer follows, in three steps: sports, leagues, teams (hub-personalize.tsx).
struct SportsSetup: View {
    let sports: SportsModel
    /// The window it stands in.
    let room: CGSize
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var leagues: [String] = []
    @State private var groups: Set<String> = []
    @State private var teams: [SportsTeam] = []
    @State private var odds = false
    @State private var league = ""
    @State private var query = ""
    @State private var found = SportsTeams.Answer()
    @State private var loading = false
    @State private var again = 0
    @FocusState private var searching: Bool

    private static let steps = [
        (trKey("Choose your sports"), trKey("Keep the sports you follow, or start with popular leagues.")),
        (trKey("Pick your leagues"), trKey("Your selections shape the live and upcoming rows.")),
        (trKey("Follow your teams"), trKey("Optional. Keep your teams close, wherever they play.")),
    ]
    private var teamLeagues: [SportsLeague] { sports.data.leagues.filter { leagues.contains($0.key) && !["combat", "boxing", "esports", "motorsport", "golf", "tennis"].contains($0.group) } }
    private var last: Bool { step == 2 || leagues.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(tr("Make it yours")) · \(step + 1)/3").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                    Text(tr(Self.steps[step].0)).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(tr(Self.steps[step].1)).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }.buttonStyle(PillButton()).accessibilityLabel(tr("Close"))
            }
            .padding(24)
            ScrollView {
                Group { switch step { case 0: chooseSports; case 1: chooseLeagues; default: chooseTeams } }
                    .padding(.horizontal, 24).padding(.bottom, 20)
                    .id(step).transition(.opacity)
            }
            HStack(spacing: 10) {
                Button(step > 0 ? tr("Back") : tr("Cancel")) { if step > 0 { go(step - 1) } else { dismiss() } }.buttonStyle(PillButton(large: true))
                Spacer()
                Text(tr("{n} leagues selected", ["n": leagues.count])).font(Typeface.small).foregroundStyle(Theme.inkSubtle).contentTransition(.numericText())
                Button(last ? tr("Save preferences") : tr("Continue")) { if last { save() } else { go(step + 1) } }.buttonStyle(PillButton(on: true, large: true)).keyboardShortcut(searching ? nil : .defaultAction)
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
        }
        .frame(width: min(760, room.width - 60), height: min(640, room.height - 40))
        .background(Theme.surface)
        .onAppear {
            leagues = sports.selected; teams = sports.favourites.teams; odds = sports.app.setting("sportsShowOdds")?.bool == true
        }
        .task(id: "\(step)|\(league)|\(again)") {
            guard step == 2, let l = teamLeagues.first(where: { $0.key == league }) else { return }
            loading = true
            let answer = await sports.teams.teams(l, force: again > 0)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { found = answer; loading = false }
        }
    }

    private func go(_ to: Int) {
        if to == 1, step == 0 { groups = Set(sports.data.leagues.filter { leagues.contains($0.key) }.map(\.group)) }
        if to == 2 { found = .init(); league = teamLeagues.first?.key ?? "" }
        query = ""; again = 0
        withAnimation(Motion.quick) { step = to }
    }

    private func save() {
        sports.personalize(leagues: leagues, teams: teams, odds: odds)
        dismiss()
    }

    // MARK: Steps

    private var chooseSports: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                ForEach(sports.data.groups) { g in
                    let own = sports.data.leagues.filter { $0.group == g.key }, on = own.contains { leagues.contains($0.key) }
                    SportsPick(on: on) { if on { leagues.removeAll { k in own.contains { $0.key == k } } } else { leagues += own.prefix(3).map(\.key) } } label: {
                        Image(systemName: SportsWords.symbol(g.key)).font(.system(size: 17)).frame(width: 26)
                        Text(verbatim: SportsWords.name(g))
                    }
                }
            }
            HStack(alignment: .top) {
                Toggle(isOn: $odds) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Show market odds")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        Text(tr("Optional Polymarket prices on event details. Off by default.")).font(Typeface.small).foregroundStyle(Theme.inkMuted)
                    }
                }
                .toggleStyle(.checkbox)
                Spacer()
                Button(tr("Use popular leagues")) { leagues = sports.data.defaults }.buttonStyle(PillButton())
            }
        }
        .animation(Motion.quick, value: leagues)
    }

    private var chooseLeagues: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageSearchField(prompt: tr("Search leagues"), text: $query, focus: $searching)
            let q = SportsText.search(query)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10)], spacing: 10) {
                ForEach(sports.data.leagues.filter { groups.contains($0.group) && (q.isEmpty || SportsText.search(SportsWords.name($0)).contains(q)) }) { l in
                    let on = leagues.contains(l.key)
                    SportsPick(on: on) { if on { leagues.removeAll { $0 == l.key } } else { leagues.append(l.key) } } label: { LeagueMark(league: l, size: 24); Text(verbatim: SportsWords.name(l)) }
                }
            }
        }
        .animation(Motion.quick, value: leagues)
    }

    @ViewBuilder private var chooseTeams: some View {
        VStack(alignment: .leading, spacing: 14) {
            if teamLeagues.isEmpty { Text(tr("Your selected sports are organized by events. You are ready to go.")).font(Typeface.body).foregroundStyle(Theme.inkMuted) } else {
                HStack(spacing: 10) {
                    SortMenu(options: teamLeagues.map { ($0.key, SportsWords.name($0)) }, value: Binding(get: { league }, set: { league = $0; query = ""; again = 0; found = .init() }), symbol: nil)
                    PageSearchField(prompt: tr("Search teams"), text: $query, focus: $searching)
                }
                if found.partial, !found.teams.isEmpty { Text(tr("This source provides a partial team list.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
                if loading, found.teams.isEmpty { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Loading teams…")).font(Typeface.body).foregroundStyle(Theme.inkMuted) } }
                else if found.teams.isEmpty {
                    Text(found.status == .notPublished ? tr("Teams will appear when this competition announces its participants.") : tr("Teams are unavailable right now. You can finish setup and try again later.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    Button(tr("Retry")) { again += 1 }.buttonStyle(PillButton())
                } else {
                    let shown = query.isEmpty ? found.teams : found.teams.filter { $0.matches(query) }
                    if shown.isEmpty { Text(tr("No teams match that search.")).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10)], spacing: 10) {
                        ForEach(shown) { t in
                            let on = teams.contains { $0.id == t.id }
                            SportsPick(on: on) { if on { teams.removeAll { $0.id == t.id } } else { teams.append(t) } } label: { TeamMark(team: t, size: 24); Text(verbatim: t.name) }
                        }
                    }
                }
            }
            if !teams.isEmpty {
                Text(tr("Following")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).padding(.top, 6)
                FlowRow(spacing: 8) {
                    ForEach(teams) { t in Button { teams.removeAll { $0.id == t.id } } label: { HStack(spacing: 6) { Text(verbatim: t.name); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) } }.buttonStyle(PillButton()) }
                }
            }
        }
        .animation(Motion.quick, value: teams)
    }
}

/// A team's mark, or its short letters.
struct TeamMark: View {
    let team: SportsTeam
    let size: CGFloat

    var body: some View {
        SportsMark([team.logo], size: size) {
            Text(verbatim: team.abbr.isEmpty ? String((team.shortName ?? team.name).prefix(3)) : team.abbr).font(.system(size: max(8, size * 0.3), weight: .bold)).foregroundStyle(Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

/// Something to pick, with a tick when it is.
struct SportsPick<Label: View>: View {
    let on: Bool
    let press: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var over = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: 10) {
                label().foregroundStyle(on ? Theme.ink : Theme.inkMuted)
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ink).transition(.opacity) }
            }
            .font(.system(size: 13, weight: .medium)).lineLimit(2).minimumScaleFactor(0.85)
            .padding(.horizontal, 12).frame(height: 46)
            .background(on ? Theme.fill : over ? Theme.fill.opacity(0.7) : Theme.fillWell, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension SportsModel {
    /// When to be told of an event (reminder-dialog.tsx).
    func askReminder(_ g: SportsGame) { app.desk.ask { close in ReminderAsk(sports: self, game: g, close: close) } }
}

private struct ReminderAsk: View {
    let sports: SportsModel
    let game: SportsGame
    let close: () -> Void
    @State private var lead = 15

    var body: some View {
        let had = sports.reminder(game)
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Remind me")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
            Text(verbatim: "\(SportsWords.title(game))\n\(SportsWords.when(game, sports.days))").font(Typeface.body).foregroundStyle(Theme.inkMuted)
            Text(tr("Notify me before the event")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            FlowRow(spacing: 8) { ForEach(SportsReminder.leads, id: \.self) { m in Button(m == 1440 ? tr("1 day before") : tr("{n} minutes before", ["n": m])) { lead = m }.buttonStyle(PillButton(on: lead == m)) } }
            Text(verbatim: (["Mac"] + SportsBell.destinations(sports.app).map(\.capitalized)).joined(separator: " + ") + " · " + tr("Keep Harbor open to deliver reminders.")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            HStack(spacing: 10) {
                if had != nil { Button(tr("Cancel reminder")) { sports.remind(nil, for: game); close() }.buttonStyle(SettingButtonStyle(danger: true)) }
                Spacer()
                Button(tr("Cancel"), action: close).buttonStyle(SettingButtonStyle()).keyboardShortcut(.cancelAction)
                Button(tr("Save reminder")) {
                    sports.remind(SportsReminder(game, lead: lead, channels: SportsBell.destinations(sports.app)), for: game)
                    sports.app.say(tr("Reminder set"), "alarm")
                    Task { await sports.app.notices.ask() }
                    close()
                }
                .buttonStyle(SettingButtonStyle(main: true)).keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 440)
        .onAppear { lead = had?.leadMinutes ?? 15 }
    }
}
