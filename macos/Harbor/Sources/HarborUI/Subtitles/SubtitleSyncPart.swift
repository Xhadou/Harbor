import HarborEngine
import HarborKit
import SwiftUI

/// Settings › Subtitles › Sync (autosync-panel.tsx).
struct SubtitleSyncPart: View {
    let model: AppModel

    static let rows: [SettingsRow] = [
        SettingsRow(id: "subtitleAutoSync", label: trKey("Auto-sync subtitles")), SettingsRow(id: "autoSyncApplyStructural", label: trKey("Apply audio-based corrections automatically")),
        SettingsRow(id: "autoSyncDrift", label: trKey("Drift monitor")),
        SettingsRow(id: "subtitleAutoSyncAsr", label: trKey("Smart resync with speech recognition")), SettingsRow(id: "subtitleAutoSyncEngine", label: trKey("Speech engine (testing)")),
        SettingsRow(id: "subtitleAutoSyncPivot", label: trKey("Match subtitles across languages (experimental)")),
        SettingsRow(id: "subtitleMoonshineLanguage", label: trKey("Moonshine language")), SettingsRow(id: "subtitles.moonshine", label: trKey("Manage Moonshine models")),
    ]

    @State private var engineMenu = MenuOpener()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingLines {
                SettingSwitch(model: model, field: "subtitleAutoSync", title: tr("Auto-sync subtitles"),
                              desc: tr("When a subtitle runs early or late, Harbor measures the speech and corrects the timing on its own. Off by default."))
            }
            if model.flag("subtitleAutoSync") {
                SettingNest {
                    VStack(alignment: .leading, spacing: 8) {
                        SettingHeading(group: tr("While auto-sync is on")).padding(.top, 14)
                        SettingLines {
                            SettingSwitch(model: model, field: "autoSyncApplyStructural", title: tr("Apply audio-based corrections automatically"),
                                          desc: tr("Apply timing corrections estimated from the audio automatically. Leave off to review these suggestions yourself. Verified exact matches still apply automatically."))
                            SettingSwitch(model: model, field: "autoSyncDrift", title: tr("Drift monitor"),
                                          desc: tr("Keeps watching through playback and gently re-nudges the timing if the subtitle slips out of sync partway through."))
                            SettingSwitch(model: model, field: "subtitleAutoSyncAsr", title: tr("Smart resync with speech recognition"),
                                          desc: tr("Transcribe brief speech samples on your device to synchronize difficult subtitles. Harbor uses an installed model matching your audio track and asks before downloading a missing one."))
                            engine
                            SettingSwitch(model: model, field: "subtitleAutoSyncPivot", title: tr("Match subtitles across languages (experimental)"),
                                          desc: tr("When the languages differ, Harbor can use a subtitle from the same release as a timing reference. With speech recognition enabled and its model installed, Auto sync and Sync from playback can also compare speech and pauses to suggest a timing shift for you to review."))
                        }
                    }
                }
                .padding(.bottom, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            Rectangle().fill(Theme.ink.opacity(0.05)).frame(height: 1)
            MoonshinePart(model: model)
        }
        .animation(Motion.quick, value: model.flag("subtitleAutoSync"))
    }

    private var engine: some View {
        let options = [("automatic", tr("Automatic (Silero → Moonshine)")), ("moonshine", tr("Moonshine direct (testing)"))]
        let now = model.setting("subtitleAutoSyncEngine")?.string == "moonshine" ? 1 : 0
        let items = options.enumerated().map { i, o in MenuButton.MenuItem(title: o.1, on: i == now) { model.change("subtitleAutoSyncEngine", .string(o.0)) } }
        return SettingLine(id: "subtitleAutoSyncEngine", title: tr("Speech engine (testing)"),
                           desc: tr("Automatic uses Silero first, then Moonshine when needed. Moonshine direct skips Silero timing matching for Sync from playback tests."),
                           press: { engineMenu.open(items) }) {
            MenuButton(label: options[now].1, items: items, opener: engineMenu)
        }
    }
}

/// A switch that is a plain setting.
private struct SettingSwitch: View {
    let model: AppModel
    let field, title, desc: String
    /// Why it can't be used now.
    var locked: String?

    var body: some View {
        let on = model.flag(field)
        SettingLine(id: field, title: title, desc: locked ?? desc, press: { flip(!on) }, step: { if ($0 > 0) != on { flip(!on) } }) {
            WhiteSwitch(on: on && locked == nil) { flip(!on) }.opacity(locked == nil ? 1 : 0.4)
        }
    }

    private func flip(_ to: Bool) { if locked == nil { model.change(field, .bool(to)) } }
}

/// The speech models: the language heard, and which are on this Mac (moonshine-model-row.tsx).
private struct MoonshinePart: View {
    let model: AppModel
    private enum Job { case runtime, download, remove }

    @State private var lang = "en"
    @State private var status: SubtitleSync.Model?
    @State private var busy: Job?
    @State private var problem: String?
    @State private var pickMenu = MenuOpener()
    @State private var manageMenu = MenuOpener()

    private func name(_ l: String) -> String { langName(l, in: Locale(identifier: Words.current.language)) }

    var body: some View {
        let chosen = model.setting("subtitleMoonshineLanguage")?.string.flatMap { SpeechModel.languages.contains($0) ? $0 : nil }
        let picks = [MenuButton.MenuItem(title: tr("Automatic (audio track)"), on: chosen == nil) { model.change("subtitleMoonshineLanguage", "auto") }]
            + SpeechModel.languages.map { l in MenuButton.MenuItem(title: name(l), on: chosen == l) { model.change("subtitleMoonshineLanguage", .string(l)) } }
        let manage = SpeechModel.languages.map { l in MenuButton.MenuItem(title: name(l), on: lang == l) { if busy == nil { lang = l } } }
        SettingLines {
            SettingLine(id: "subtitleMoonshineLanguage", title: tr("Moonshine language"),
                        desc: tr("Automatic uses the currently selected audio track. It never guesses from subtitles or downloads a model without approval. Override this if an audio track has incorrect language metadata."),
                        press: { pickMenu.open(picks) }) {
                MenuButton(label: chosen.map(name) ?? tr("Automatic (audio track)"), items: picks, opener: pickMenu)
            }
            SettingLine(id: "subtitles.moonshine", title: tr("Manage Moonshine models"),
                        desc: tr("Download only the languages you want. Models remain installed between playback sessions; switching languages does not trigger a download. Silero works without Moonshine models."),
                        press: { manageMenu.open(manage) }) {
                MenuButton(label: name(lang), items: manage, opener: manageMenu)
            }
            if let next = job {
                SettingLine(id: "subtitles.moonshine.model", title: next.title, danger: false, press: { run(next.job) }) {
                    Button(next.action) { run(next.job) }.buttonStyle(SettingButtonStyle(main: next.job != .remove, danger: next.job == .remove)).disabled(busy != nil)
                }
            } else {
                Text(status == nil ? tr("Checking Moonshine…") : tr("The experimental runtime needs Python 3. Native runtime bundling is not yet available in this build."))
                    .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).padding(14).frame(minHeight: 60)
            }
            if let problem {
                Text("\(tr("Moonshine operation failed")): \(problem)").font(.system(size: 13)).foregroundStyle(Theme.danger).padding(14).fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(Motion.quick, value: status)
        .animation(Motion.quick, value: busy)
        .animation(Motion.quick, value: problem)
        .onChange(of: chosen, initial: true) { _, l in if let l { lang = l } }
        .task(id: lang) { await look() }
    }

    private var job: (job: Job, title: String, action: String)? {
        guard let status, status.supported else { return nil }
        let working = tr("Processing Moonshine request…")
        if !status.runtimeInstalled { return (.runtime, busy != nil ? working : "Moonshine", busy != nil ? tr("Installing…") : tr("Install Moonshine test runtime")) }
        if status.installed { return (.remove, busy != nil ? working : tr("Language model installed"), busy != nil ? tr("Removing…") : tr("Remove model")) }
        return (.download, busy != nil ? working : tr("Language model not installed"), busy != nil ? tr("Downloading…") : tr("Download language model"))
    }

    private var sync: SubtitleSync? { model.subtitleEngine()?.subtitleSync }

    private func look() async {
        status = nil; problem = nil
        let asked = lang
        do {
            guard let found = try await sync?.model(asked) else { return }
            if asked == lang { status = found }
        } catch { if asked == lang, !(error is CancellationError) { problem = error.localizedDescription } }
    }

    private func run(_ job: Job) {
        guard busy == nil, let sync else { return }
        busy = job; problem = nil
        let lang = lang
        Task {
            do {
                switch job {
                case .runtime: try await sync.installRuntime()
                case .download: try await sync.downloadModel(lang)
                case .remove: try await sync.removeModel(lang)
                }
                status = try await sync.model(lang)
            } catch { problem = error.localizedDescription }
            busy = nil
        }
    }
}

// MARK: Shared corrections

struct CommunitySyncPart: View {
    let model: AppModel

    static let rows: [SettingsRow] = [
        SettingsRow(id: "subtitleAutoSyncCrowd", label: trKey("Use community corrections")), SettingsRow(id: "communitySyncUrl", label: trKey("Community sync server")),
        SettingsRow(id: "communitySyncOptOut", label: trKey("Private mode")),
    ]

    var body: some View {
        let server = (model.setting("communitySyncUrl")?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        SettingLines {
            SettingSwitch(model: model, field: "subtitleAutoSyncCrowd", title: tr("Use community corrections"),
                          desc: tr("Check the shared database first. When this exact subtitle has already been synced by someone else, yours snaps into place with no analysis."),
                          locked: model.flag("communitySyncOptOut") ? tr("Private mode is on, so nothing is looked up or contributed from this device.") : nil)
            SettingLine(id: "communitySyncUrl", title: tr("Community sync server"),
                        desc: server.isEmpty ? tr("No server is set, so nothing is looked up or shared. You can point it at a server you run yourself.") : server, press: { ask(server) }) {
                Button(server.isEmpty ? tr("Use my own server") : tr("Change server")) { ask(server) }.buttonStyle(.setting)
            }
            SettingSwitch(model: model, field: "communitySyncOptOut", title: tr("Private mode"),
                          desc: tr("Never contact the community server in either direction. Nothing is looked up and nothing is contributed from this device."))
        }
        .animation(Motion.quick, value: model.flag("communitySyncOptOut"))
    }

    private func ask(_ now: String) { model.center.ask { close in ServerDialog(model: model, now: now, close: close) } }
}

private struct ServerDialog: View {
    let model: AppModel
    let now: String
    let close: () -> Void
    @State private var text = ""
    @State private var wrong = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Community sync server"), text: tr("Leave this blank to keep it off, or enter the address of a server you run yourself."))
            VStack(alignment: .leading, spacing: 8) {
                SettingField(placeholder: "https://sync.example.com", text: $text, width: 440, focus: $focused, submit: save)
                if wrong {
                    Text(tr("Enter a full http:// or https:// address, or leave blank to use Harbor's server.")).font(.system(size: 13)).foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true).transition(.opacity)
                }
                Text(tr("Private mode stops all contact with this server in either direction.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("Save"), action: save).buttonStyle(.settingMain)
            }
        }
        .frame(width: 440)
        .animation(Motion.quick, value: wrong)
        .onChange(of: text) { wrong = false }
        .onAppear { text = now }
        .task { try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private func save() {
        let next = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !next.isEmpty {
            guard let u = URLComponents(string: next), ["http", "https"].contains(u.scheme?.lowercased()), u.host?.isEmpty == false else { wrong = true; return }
        }
        if next != now { model.change("communitySyncUrl", .string(next)); model.center.say(tr("Saved.")) }
        close()
    }
}
