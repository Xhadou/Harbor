import HarborKit
import SwiftUI

/// Settings › Up next: when "More like this" comes and what it does (up-next-tab.tsx).
struct EndScreenPart: View {
    let model: AppModel
    /// "Custom" stays picked while the time typed happens to be one of the others.
    @State private var own = false
    @State private var minutes = ""
    @State private var seconds = ""
    @FocusState private var inMinutes: Bool
    @FocusState private var inSeconds: Bool
    @Environment(\.settingsLeaveField) private var leave

    static let section = SettingsSection(
        title: trKey("More like this at the end"),
        subtitle: trKey("Show recommendations when a movie, series finale or anime film finishes. At the end the card fills the screen; before the end the film shrinks to a corner and keeps playing behind it."),
        rows: [lead, custom] + rest, view: .made { AnyView(EndScreenPart(model: $0)) })

    private static let lead = SettingsCatalog.menu("endScreenLeadSec", trKey("When it appears"), nil, [
        (JSON(EndScreenRule.atEnd), trKey("At the end")), (0, trKey("Off")), (30, trKey("30s")), (60, trKey("1 min")), (120, trKey("2 min")), (180, trKey("3 min")), (300, trKey("5 min")),
        ("custom", trKey("Custom")),
    ])
    private static let custom = SettingsRow(id: "endScreenLeadSec.custom", label: trKey("Custom lead time"),
                                            desc: trKey("Type an exact time up to 30 minutes. Minutes alone count as 00 seconds; seconds alone count as 0 minutes."))
    private static let rest: [SettingsRow] = [
        SettingsCatalog.toggle("hideWatchedInMoreLikeThis", trKey("Hide watched titles"),
                               trKey("Skip recommendations you've already watched. Uses the same watch history as Hide watched titles in the featured hero."), shown: { !off($0) }),
        SettingsCatalog.toggle("moreLikeThisOnAiringSeries", trKey("On still-airing series"),
                               trKey("Show More Like This after the latest aired episode, even when future episodes are listed. It still won't appear before the latest aired episode."), shown: { !off($0) }),
        SettingsRow(id: "endScreenCountdownSec", label: trKey("Countdown"), desc: trKey("Act automatically if nothing is chosen before time runs out."), shown: { !off($0) },
                    get: { .bool(countdown($0) > 0) }, set: { $0.change("endScreenCountdownSec", $1.looseBool == true ? 15 : 0) }),
        SettingsRow(id: "endScreenCountdownSec.length", label: trKey("Countdown length"), desc: trKey("How long Harbor waits before acting on the countdown."),
                    control: .menu { _ in EndScreenRule.countdowns.map { SettingsOption(value: JSON($0), label: tr("{n}s", ["n": $0]), plain: true) } },
                    shown: { !off($0) && countdown($0) > 0 }, get: { $0.setting("endScreenCountdownSec") }, set: { $0.change("endScreenCountdownSec", $1) }),
        SettingsCatalog.segments("endScreenOnZero", trKey("When the countdown ends"), trKey("Close the player, or start whichever recommendation is focused."),
                                 [("close", trKey("Close player")), ("play", trKey("Play focused"))], shown: { !off($0) && countdown($0) > 0 }),
    ]

    private static func now(_ m: AppModel) -> Int { m.setting("endScreenLeadSec")?.looseInt ?? EndScreenRule.atEnd }
    private static func off(_ m: AppModel) -> Bool { now(m) == 0 }
    private static func countdown(_ m: AppModel) -> Int { m.setting("endScreenCountdownSec")?.looseInt ?? 15 }

    var body: some View {
        let now = Self.now(model), custom = own || !EndScreenRule.leads.contains(now)
        SettingLines {
            CatalogRow(model: model, row: leadRow(custom: custom))
            if custom { typed }
            ForEach(Self.rest.filter { $0.shown(model) }) { CatalogRow(model: model, row: $0) }
        }
        .animation(Motion.quick, value: Self.rest.map { $0.shown(model) } + [custom])
        .onAppear { fill() }
        .onChange(of: now) { fill() }
    }

    private func leadRow(custom: Bool) -> SettingsRow {
        var row = Self.lead
        row.get = { custom ? "custom" : JSON(Self.now($0)) }
        row.set = { m, v in
            own = v.text == "custom"
            if !own { m.change("endScreenLeadSec", v) } else if EndScreenRule.leads.contains(Self.now(m)) { m.change("endScreenLeadSec", 240) }
        }
        return row
    }

    private var typed: some View {
        SettingLine(id: Self.custom.id, title: tr(Self.custom.label), desc: Self.custom.desc.map { tr($0) }, press: { inMinutes = true }) {
            HStack(spacing: 8) {
                SettingField(placeholder: "0", text: $minutes, width: 60, focus: $inMinutes, submit: done).accessibilityLabel(tr("Minutes"))
                Text(tr("min")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                SettingField(placeholder: "0", text: $seconds, width: 60, focus: $inSeconds, submit: done).accessibilityLabel(tr("Seconds"))
                Text(tr("sec")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            }
            .fixedSize()
        }
        .onChange(of: [minutes, seconds]) { if inMinutes || inSeconds { keep() } }
        .onChange(of: inMinutes || inSeconds) { _, on in if !on { fill() } }
    }

    private func keep() { if let s = EndScreenRule.lead(minutes: minutes, seconds: seconds) { model.change("endScreenLeadSec", JSON(s)) } }

    /// The time as it was kept: what was typed past the most is seen to have been cut.
    private func fill() {
        let now = Self.now(model)
        guard now > 0, !inMinutes, !inSeconds else { return }
        minutes = String(now / 60)
        seconds = String(now % 60)
    }

    private func done() { inMinutes = false; inSeconds = false; leave() }
}
