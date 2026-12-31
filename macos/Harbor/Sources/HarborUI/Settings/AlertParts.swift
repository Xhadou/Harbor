import HarborKit
import SwiftUI

// Webhooks (webhooks-panel.tsx): where alerts go, what is told, and rules.

extension SettingsCatalog {
    private static func alert(_ id: String, _ label: String, _ desc: String?, get: @escaping @MainActor (AlertSettings) -> Bool, set: @escaping @MainActor (inout AlertSettings, Bool) -> Void) -> SettingsRow {
        SettingsRow(id: "webhooks.\(id)", label: label, desc: desc, get: { .bool(get($0.extras.alerts.settings)) }, set: { m, v in m.extras.alerts.change { set(&$0, v.looseBool ?? false) } })
    }

    private static func source(_ s: CalendarSource, _ label: String, _ desc: String) -> SettingsRow {
        alert("source.\(s.rawValue)", label, desc, get: { $0.sends(s) }, set: { $0.turn(s, $1) })
    }

    private static let noTmdb: @MainActor (AppModel) -> Bool = { $0.browse?.hasKey != true }

    static let webhooks = SettingsPage(id: "webhooks", label: trKey("Webhooks"), symbol: "bell.badge", under: .system,
                                                    about: trKey("Get alerts about new releases."), tabs: [
        SettingsTab(id: "webhooks", label: trKey("Webhooks"), sections: [
            SettingsSection(title: trKey("Where alerts go"), subtitle: trKey("Connect Discord or Telegram, or turn on desktop notifications, and Harbor alerts you when something you follow is about to drop. Hit Send test to send yourself a sample first."),
                            rows: [toggle("webhooks.desktop", trKey("Desktop notifications")), toggle("webhooks.discord", trKey("Discord webhook URL")), toggle("webhooks.telegram", "Telegram")],
                            view: .made { AnyView(AlertWaysPart(model: $0, desk: $0.extras.alerts)) }),
            SettingsSection(title: trKey("What to send"), subtitle: trKey("Choose the calendars to follow. A release appears once in your alerts, even if several calendars list it."), rows: [
                source(.library, trKey("My library"), trKey("Episodes and movies from shows you've saved.")),
                locked(source(.all, trKey("All upcoming"), trKey("Everything releasing in the current month from TMDB.")), trKey("Add a TMDB key first."), noTmdb),
                locked(source(.trakt, trKey("My Trakt"), trKey("Upcoming episodes and movies from your Trakt watchlist.")), trKey("Connect Trakt first.")) { $0.browse?.lists.connected.contains(.trakt) != true },
                source(.anticipated, trKey("Anticipated"), trKey("The most anticipated upcoming releases on Trakt. No login needed.")),
                locked(source(.custom, trKey("Custom calendar"), trKey("Anything matching your Custom calendar: tracked people, genres, providers, countries.")), trKey("Add a TMDB key first."), noTmdb),
            ]),
            SettingsSection(title: trKey("Media types"), subtitle: trKey("Choose which types of releases to include in calendar alerts."), rows: [
                alert("movies", trKey("Movies"), trKey("Include film releases from every source you turned on above."), get: { $0.takes("notifyMovies") }, set: { $0.turn("notifyMovies", $1) }),
                alert("tv", trKey("TV"), trKey("Include series premieres and new episodes. Anime is counted separately."), get: { $0.takes("notifyTv") }, set: { $0.turn("notifyTv", $1) }),
                alert("anime", trKey("Anime"), trKey("Include anime episodes and seasons, even when TV is turned off."), get: { $0.takes("notifyAnime") }, set: { $0.turn("notifyAnime", $1) }),
            ]),
            SettingsSection(title: trKey("Rules"), subtitle: trKey("Choose which releases trigger an alert and where each alert goes."), rows: [toggle("webhooks.rules", trKey("New rule"))],
                            view: .made { AnyView(AlertRulesPart(model: $0, desk: $0.extras.alerts)) }),
        ]),
    ])
}

private struct AlertWaysPart: View {
    let model: AppModel
    let desk: AlertDesk
    /// macOS said no when alerts on this Mac were asked for.
    @State private var blocked = false
    @State private var discord = ""
    @State private var token = ""
    @State private var chat = ""
    @FocusState private var onDiscord: Bool
    @FocusState private var onToken: Bool
    @FocusState private var onChat: Bool

    var body: some View {
        let s = desk.settings
        SettingLines {
            SettingLine(id: "webhooks.desktop", title: tr("Desktop notifications"), desc: blocked ? tr("Notifications are blocked for Harbor. Enable them in your system settings, then turn this back on.")
                            : desk.tested[.desktop] ?? tr("Shows alerts as system notifications while Harbor is open."), danger: blocked, press: turnDesktop) {
                HStack(spacing: 12) {
                    test(.desktop)
                    WhiteSwitch(on: s.desktop, flip: turnDesktop)
                }
            }
            SettingLine(id: "webhooks.discord", title: tr("Discord webhook URL"), desc: desk.tested[.discord] ?? tr("In the channel's settings, under Integrations, make a new webhook and copy its URL."), press: { onDiscord = true }) {
                HStack(spacing: 12) {
                    test(.discord)
                    SettingField(placeholder: "https://discord.com/api/webhooks/…", text: $discord, secure: true, focus: $onDiscord) { onDiscord = false }
                }
            }
            AlertGuide(way: .discord)
            SettingLine(id: "webhooks.telegram", title: "Telegram", desc: desk.tested[.telegram] ?? tr("Message @BotFather to make a bot and get its token, and @userinfobot for your chat ID."), press: { onToken = true }) {
                HStack(spacing: 12) {
                    test(.telegram)
                    VStack(spacing: 8) {
                        SettingField(placeholder: tr("Bot token"), text: $token, secure: true, focus: $onToken) { onChat = true }
                        SettingField(placeholder: tr("Chat ID"), text: $chat, focus: $onChat) { onChat = false }
                    }
                }
            }
            AlertGuide(way: .telegram)
        }
        .animation(Motion.quick, value: blocked)
        .task { await desk.read(); fill() }
        .onChange(of: onDiscord) { if !onDiscord, discord != s.discord { desk.change { $0.put(.discord, discord) } } }
        .onChange(of: onToken || onChat) { _, on in
            let now = AlertSettings.telegramAddress(token: token, chat: chat)
            if !on, now != s.telegram { desk.change { $0.put(.telegram, now) } }
        }
    }

    private func turnDesktop() {
        guard !desk.settings.desktop else { blocked = false; return desk.change { $0.turn("desktopEnabled", false) } }
        Task {
            let may = await model.notices.ask()
            blocked = !may
            if may { desk.change { $0.turn("desktopEnabled", true) } }
        }
    }

    private func fill() {
        discord = desk.settings.discord
        (token, chat) = AlertSettings.telegramParts(desk.settings.telegram)
    }

    private func test(_ way: AlertWay) -> some View {
        Button(desk.sending == way ? tr("Sending…") : tr("Send test")) { desk.test(way) }.buttonStyle(.setting).disabled(!desk.settings.ready(way) || desk.sending != nil).fixedSize()
    }
}

private struct AlertRulesPart: View {
    let model: AppModel
    let desk: AlertDesk

    var body: some View {
        let any = AlertWay.allCases.contains(where: desk.settings.ready)
        VStack(alignment: .leading, spacing: 16) {
            if desk.rules.isEmpty {
                Text(any ? tr("No rules yet. Add one to choose which releases you hear about.") : tr("Add a Discord or Telegram destination, or turn on Desktop notifications, first. Rules need somewhere to send their alerts."))
                    .font(.system(size: 14)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            } else {
                SettingLines {
                    ForEach(desk.rules) { r in
                        SettingLine(id: "rule.\(r.id)", title: r.name, desc: says(r), press: { edit(r) }) {
                            HStack(spacing: 6) {
                                SettingIcon(symbol: "pencil", label: tr("Edit rule")) { edit(r) }
                                SettingIcon(symbol: "trash", label: tr("Delete rule"), danger: true) {
                                    model.center.confirm(tr("Delete this rule?"), r.name, tr("Delete rule"), dismiss: tr("Keep rule")) { desk.remove(r) }
                                }
                                WhiteSwitch(on: r.on) { var r = r; r.on.toggle(); desk.put(r) }
                            }
                        }
                        .opacity(r.on ? 1 : 0.55)
                    }
                }
            }
            Button(tr("New rule"), systemImage: "plus") { edit(nil) }.buttonStyle(.setting).disabled(!any)
        }
        .animation(Motion.quick, value: any)
    }

    private func says(_ r: AlertRule) -> String {
        ([r.event.map { tr($0.label) }] + [AlertTicks.said(r, people: CalendarChoices(settings: model.settings).people)] + [Self.names(r.ways)] + [r.on ? nil : tr("Paused")]).compactMap { $0 }.joined(separator: " · ")
    }

    static func names(_ ways: Set<AlertWay>) -> String {
        AlertWay.allCases.filter(ways.contains).map { $0 == .desktop ? tr("Desktop") : $0.rawValue.capitalized }.joined(separator: ", ")
    }

    private func edit(_ r: AlertRule?) {
        let ways = Set(AlertWay.allCases.filter(desk.settings.ready))
        model.center.ask { close in
            AlertRuleForm(desk: desk, people: CalendarChoices(settings: model.settings).people, rule: r ?? AlertRule(id: UUID().uuidString.lowercased(), name: "", event: .newMovie, ways: ways), isNew: r == nil, ready: ways, close: close)
        }
    }
}

private struct AlertRuleForm: View {
    let desk: AlertDesk
    /// Those the custom calendar follows.
    let people: [CalendarChoices.Named]
    @State var rule: AlertRule
    let isNew: Bool
    let ready: Set<AlertWay>
    let close: () -> Void
    @FocusState private var naming: Bool

    /// A rule a newer build made reads as the first kind until another is chosen.
    private var event: AlertRule.Event { rule.event ?? .newMovie }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(isNew ? tr("New rule") : tr("Edit rule")).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            // The buttons under it stay in reach in a low window.
            ViewThatFits(in: .vertical) {
                fields
                ScrollView { fields }.scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("common.save"), action: save).buttonStyle(.setting).keyboardShortcut(.defaultAction).disabled(rule.ways.isEmpty)
            }
        }
        // Narrower than that only where the window is.
        .frame(maxWidth: 400)
        .animation(Motion.quick, value: event)
        .onAppear { naming = isNew }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingField(placeholder: tr("Rule name"), text: Binding(get: { rule.name }, set: { rule.name = $0 }), width: 400, focus: $naming, submit: save)
            line(tr("When this happens")) {
                PanelMenu { ForEach(AlertRule.Event.allCases, id: \.self) { e in PanelChoice(tr(e.label), on: e == event) { turn(to: e) } } } label: { MenuButtonLabel(text: tr(event.label)) }.buttonStyle(.plain).fixedSize()
            }
            if event == .liveTvEvent {
                line(tr("Heads-up time")) {
                    PanelMenu { ForEach(AlertRule.leads, id: \.self) { n in PanelChoice(AlertTicks.lead(n), on: rule.leadMinutes == n) { rule.leadMinutes = n } } } label: { MenuButtonLabel(text: AlertTicks.lead(rule.leadMinutes)) }.buttonStyle(.plain).fixedSize()
                }
                line(tr("Only my favorited channels")) { WhiteSwitch(on: rule.favoritesOnly) { rule.favoritesOnly.toggle() } }
            } else if [.fromTrackedPerson, .fromGenre, .fromProvider, .fromCountry].contains(event) {
                AlertTicks(rule: $rule, event: event, people: people)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Send it to")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                if ready.count < AlertWay.allCases.count {
                    Text(tr("One that is dimmed has to be set up first, under Where alerts go.")).font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(AlertWay.allCases, id: \.self) { w in
                    line(w == .desktop ? tr("Desktop") : w.rawValue.capitalized) {
                        WhiteSwitch(on: rule.ways.contains(w)) { if rule.ways.contains(w) { rule.ways.remove(w) } else { rule.ways.insert(w) } }.disabled(!ready.contains(w))
                    }
                    .opacity(ready.contains(w) ? 1 : 0.45)
                }
            }
            // What the rule does, in a sentence; or what it still lacks.
            Text(rule.ways.isEmpty ? tr("Pick at least one channel to notify.")
                 : tr("{trigger}. Sends to {channels}.", ["trigger": tr(event.label), "channels": AlertRulesPart.names(rule.ways)]))
                .font(.system(size: 13)).foregroundStyle(rule.ways.isEmpty ? Theme.danger : Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(title).font(.system(size: 14)).foregroundStyle(Theme.ink); Spacer(minLength: 16); control() }
    }

    private func turn(to e: AlertRule.Event) {
        // A name it was given for want of one goes with what it said.
        if rule.name == tr(event.label) { rule.name = "" }
        rule.become(e)
    }

    private func save() {
        guard !rule.ways.isEmpty else { return }
        if rule.name.trimmingCharacters(in: .whitespaces).isEmpty { rule.name = tr(event.label) }
        desk.put(rule)
        close()
    }
}

// Advanced › About: the setup again, and the tips.
extension SettingsCatalog {
    static let onboardingSection = SettingsSection(
        title: trKey("Onboarding"), subtitle: trKey("Replay the walkthrough or unhide every dismissed tip in the app."),
        rows: [toggle("onboarding.replay", trKey("Replay walkthrough"))], view: .made { AnyView(OnboardingPart(model: $0)) })
}

private struct OnboardingPart: View {
    let model: AppModel
    @State private var done = false

    var body: some View {
        SettingLines {
            SettingLine(id: "onboarding.replay", title: tr("Replay walkthrough"), desc: tr("Re-runs the welcome flow and clears every dismissed tip."), press: replay) {
                Button(tr("Replay"), action: replay).buttonStyle(.setting)
            }
            SettingLine(id: "onboarding.tips", title: tr("Restore dismissed hints"), desc: tr("Brings back the small in-app tips you've dismissed without redoing the welcome flow."), press: reset) {
                Button(done ? tr("Restored") : tr("Restore"), action: reset).buttonStyle(.setting)
            }
        }
    }

    private func replay() {
        model.extras.greetings.tips.resetTips()
        model.closeSettings()
        Task { try? await Task.sleep(for: .milliseconds(450)); model.extras.greetings.go(.language) }
    }

    private func reset() {
        model.extras.greetings.tips.resetTips()
        withAnimation(Motion.quick) { done = true }
        Task { try? await Task.sleep(for: .seconds(1.6)); withAnimation(Motion.quick) { done = false } }
    }
}
