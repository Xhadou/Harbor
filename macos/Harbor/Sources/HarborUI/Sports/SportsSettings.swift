import HarborKit

/// What Settings has on Sports (sports-access-row.tsx, sports-api-setting.tsx).
extension SettingsCatalog {
    static let sports: [SettingsSection] = [
        SettingsSection(title: trKey("Sports"), rows: [
            SettingsRow(id: "sports.show", label: trKey("Show Sports"), desc: trKey("Show Sports in navigation. You must acknowledge the Sports notice before the page loads."),
                        get: { .bool($0.extras.sports.consent != .declined) }, set: { $0.extras.sports.answer($1.bool == true ? .unknown : .declined) },
                        says: { available($0) ? nil : tr("Turn on Sports without a provider, or add a Live TV, M3U or Xtream source.") }, rests: { !available($0) }),
            toggle("sportsWithoutProvider", trKey("Show Sports without a TV provider"),
                   trKey("Scores, schedules and standings come from public sports data and need no provider. Harbor does not supply streams: watching a game still needs your own Live TV, M3U or Xtream source.")),
            SettingsRow(id: "sports.notice", label: trKey("Review Sports notice"), desc: trKey("Enabling Sports does not accept the notice. Your choice is kept on this device and is not synced to your account."),
                        control: .button(trKey("Open")) { $0.extras.sports.answer(.unknown); $0.goTo(.sports) }, rests: { !available($0) }),
        ], shown: { $0.active?.kid != true }),
        SettingsSection(title: trKey("Sports metadata"), subtitle: trKey("Optional schedules and scores for selected {football} and hockey competitions. Your API-Sports plan and request limits apply."), filled: ["football": trKey("Soccer")],
                        rows: [toggle(SportsKey.key, trKey("API-Sports key"))],
                        view: .keys([KeyRow(field: SportsKey.key, label: trKey("API-Sports key"), desc: trKey("Saving does not verify your key. Sports uses it when loading supported competitions."),
                                            placeholder: trKey("Paste your API-Sports key"), page: (trKey("API-Sports dashboard"), "https://dashboard.api-sports.io/"))]),
                        shown: { $0.active?.kid != true }),
    ]

    private static func available(_ m: AppModel) -> Bool { m.extras.sports.hasChannels || m.setting("sportsWithoutProvider")?.bool == true }
}

extension AppModel {
    /// The API-Sports key travels as a sign-in does.
    func keepSportsKey(_ p: Profile, _ typed: String) async -> Bool {
        if !p.isPrimary, !typed.isEmpty { await trackers.setSource(p.syncId, SportsKey.key, "own") }
        await trackers.setSportsKey(p.syncId, typed)
        await readConnections()
        extras.sports.check()
        return true
    }
}
