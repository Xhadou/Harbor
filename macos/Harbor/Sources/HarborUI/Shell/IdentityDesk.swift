import HarborKit
import SwiftUI

/// A profile's own picture. An account carries only the apps' pictures, so one from a file stays on this Mac
/// (portableAvatar in profile-sync/roster.ts), and goes to the page friends see when it is the primary's.
@MainActor @Observable
final class OwnPictures {
    static let shared = OwnPictures()
    private var read: [String: SystemPicture?] = [:]

    private static func file(_ syncId: String) -> URL { AppPaths.support.appending(path: "profile-pictures/\(syncId.filter { $0.isLetter || $0.isNumber || "-_".contains($0) }).png") }

    func image(_ syncId: String) -> SystemPicture? {
        if let known = read[syncId] { return known }
        // One that moves is a GIF whatever its file is called.
        let image = (try? Data(contentsOf: Self.file(syncId))).flatMap(SystemPicture.init(data:))
        // Not while a view draws.
        Task { read[syncId] = .some(image) }
        return image
    }

    func put(_ png: Data?, for syncId: String) {
        let file = Self.file(syncId)
        if let png {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? png.write(to: file, options: .atomic)
        } else { try? FileManager.default.removeItem(at: file) }
        read[syncId] = .some(png.flatMap(SystemPicture.init(data:)))
    }
}

/// The account's name and picture as friends see them, kept with the primary profile's.
@MainActor @Observable
final class IdentityDesk {
    private(set) var phase = NameSync.Phase.idle
    @ObservationIgnored private var sync: (account: String, id: String, name: NameSync)?
    @ObservationIgnored private unowned let app: AppModel
    init(app: AppModel) { self.app = app }

    /// A profile came in, or the roster changed.
    func turn(to p: Profile?) {
        guard let p, p.isPrimary, let account = app.harbor.accountId, app.harbor.signedIn else { return }
        if let sync, sync.account == account, sync.id == p.syncId { Task { await sync.name.update(p.name) }; return }
        sync?.name.stop()
        let app = app, id = p.syncId
        let name = NameSync(app.harbor, name: p.name, apply: { theirs in
            guard let now = app.profiles.first(where: { $0.syncId == id }), now.name != theirs else { return }
            Task { await app.edit { renameProfile($0, syncId: id, name: theirs, now: $1) } }
        }, tell: { [weak self] phase in withAnimation(Motion.quick) { self?.phase = phase } })
        sync = (account, id, name)
        Task { await name.start() }
    }

    /// The account goes by the new primary's name from now on; else the next launch would name that profile after the old one.
    func crowned(_ p: Profile) {
        stop()
        guard app.harbor.signedIn, NameSync.usable(p.name) else { return }
        Task {
            do { try await app.harbor.setAlias(p.name) } catch { log.warning("the account keeps the old primary's name") }
            turn(to: app.active)
        }
    }

    func stop() { sync?.name.stop(); sync = nil; phase = .idle }
    func retry() { if let sync { Task { await sync.name.retry() } } }

    var words: String? {
        switch phase {
        case .idle: nil
        case .saving: tr("Syncing display name…")
        case .saved: tr("Display name saved to your Harbor account.")
        case .failed: tr("Could not sync your display name. Check your connection and try again.")
        }
    }

    func picture(_ image: Data?, of p: Profile) {
        guard p.isPrimary, app.harbor.signedIn else { return }
        Task { try? await app.harbor.setPicture(image) }
    }
}

extension AppModel {
    /// Keeps on this Mac what the household chose; another profile's own preference isn't it.
    func noteWho() {
        if let p = active, let on = setting("profileEntrySound")?.bool { store.set(on ? "on" : "off", for: Self.entrySound(p.syncId)) }
        guard let p = active, p.isPrimary || p.settingsLinked || allows(.profilePrompt), let i = setting("profilePromptInterval")?.string else { return }
        WhoPrompt(store).keep(interval: i)
    }

    /// Back at the window after the time is up. Not over something that plays.
    func askWhoAgain() {
        guard phase == .main, playback == nil, !settingUp, WhoPrompt(store).due(profiles) else { return }
        switchProfile()
    }
}

extension SettingsCatalog {
    static let startupSection = SettingsSection(title: trKey("Startup & default"), rows: [
        SettingsRow(id: "profilePromptInterval", label: trKey("Who's watching"), desc: trKey("Choose when Harbor asks you to pick a profile. Timed prompts appear when you return to Harbor."),
                    control: .menu { _ in
                        [("launch", trKey("Every launch")), ("15m", trKey("Every 15 min")), ("30m", trKey("Every 30 min")), ("never", trKey("Never"))].map { SettingsOption(value: .string($0.0), label: $0.1) }
                    }, set: { m, v in m.change("profilePromptInterval", v); m.noteWho() }),
        SettingsRow(id: "profileEntrySound", label: trKey("Sound when a profile opens"), desc: trKey("Plays as the app opens from Who's watching, and when you switch profile."),
                    control: .toggle, set: { m, v in m.change("profileEntrySound", v); m.noteWho() }),
    ], shown: { $0.profiles.count > 1 && $0.allows(.profilePrompt) })
}
