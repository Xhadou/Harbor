import HarborKit
import SwiftUI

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
                        view: .made { AnyView(SportsKeyPart(model: $0, row: KeyRow(field: SportsKey.key, label: trKey("API-Sports key"), desc: trKey("Saving does not verify your key. Sports uses it when loading supported competitions."),
                                            placeholder: trKey("Paste your API-Sports key"), page: (trKey("API-Sports dashboard"), "https://dashboard.api-sports.io/"),
                                            clear: trKey("Clear key"), failure: trKey("The key could not be saved. Your previous key is unchanged.")))) },
                        shown: { $0.active?.kid != true }),
    ]

    private static func available(_ m: AppModel) -> Bool { m.extras.sports.hasChannels || m.setting("sportsWithoutProvider")?.bool == true }
}

/// The key's line, and what API-Sports last answered to it.
private struct SportsKeyPart: View {
    let model: AppModel
    let row: KeyRow
    @State private var said: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            KeysPart(model: model, rows: [row])
            ForEach(said, id: \.self) { Text(tr($0)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
        }
        .task(id: model.center.keys[row.field]?.value) {
            while !Task.isCancelled {
                let now = await words()
                if now != said { withAnimation(Motion.quick) { said = now } }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func words() async -> [String] {
        guard let a = model.extras.sports.model?.account else { return [] }
        var out: [String] = []
        for football in [true, false] { if let w = Self.words[await a.status(football: football)], !out.contains(w) { out.append(w) } }
        return out
    }

    private static let words: [SportsAccount.Status: String] = [
        .invalidKey: trKey("API-Sports rejected this key. Check it in your API-Sports dashboard."),
        .quota: trKey("Your API-Sports request allowance is exhausted. Public feeds remain available."),
        .rateLimit: trKey("API-Sports is limiting requests. Harbor will retry after the waiting period."),
        .unavailable: trKey("API-Sports is unavailable right now. Public feeds remain available."),
    ]
}

extension AppModel {
    /// The API-Sports key travels as a sign-in does.
    func keepSportsKey(_ p: Profile, _ typed: String) async -> Bool {
        if !p.isPrimary, !typed.isEmpty { await trackers.setSource(p.syncId, SportsKey.key, "own") }
        await trackers.setSportsKey(p.syncId, typed)
        guard await trackers.sportsKey(p.syncId) == typed else { return false }
        await readConnections()
        extras.sports.check()
        return true
    }
}
