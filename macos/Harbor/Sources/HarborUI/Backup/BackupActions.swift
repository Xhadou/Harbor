import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// Saving the active profile's setup to a file, and taking one back.
/// How far a restore came: `nothing` before the account was reached.
enum BackupOutcome { case done, nothing, partly }

extension AppModel {
    /// What the active profile has, under the current app's names. Throws when its addons can't be read:
    /// a file without them would look whole.
    func backupEntries() async throws -> [String: String] {
        guard let p = active else { return [:] }
        await flushSettings()
        await center.homeSaving?.value
        let held = await vault.parts(p.syncId)
        var parts = BackupParts(settings: await readSettings(p.syncId), arranged: held.arranged, sealed: held.sealed, library: held.library,
                                watching: held.watching, watched: held.watched, isPrimary: p.isPrimary)
        // Its own only: what it takes from the primary is the primary's to save.
        parts.signins = await vault.signins(p.syncId).compactMapValues(\.v).filter { !$0.value.isEmpty }
        if allows(.stremioAccount), let shelf = await addonShelf() { parts.addons = try await shelf.read() }
        return BackupMaker.entries(parts, profile: p.syncId, store: store, secrets: secrets)
    }

    /// False when the viewer thought better of it.
    func saveBackup(_ entries: [String: String], wanted: [BackupSection], passphrase: String?) async throws -> Bool {
        guard let to = await backupPlace() else { return false }
        let app = Self.version
        // Making the key takes its time, on purpose.
        try await Task.detached(priority: .userInitiated) {
            try Data(BackupFile.make(entries, wanted: wanted, passphrase: passphrase, app: app).text.utf8).write(to: to, options: .atomic)
        }.value
        return true
    }

    private func backupPlace() async -> URL? {
        if let dev = environment["HARBOR_DEV_BACKUP"] { return URL(filePath: dev) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "harbor-backup-\(Date.now.ISO8601Format(.iso8601.year().month().day())).harbx"
        panel.allowedContentTypes = [UTType(filenameExtension: "harbx")].compactMap(\.self)
        return await panel.begin() == .OK ? panel.url : nil
    }

    func pickBackup() async -> URL? {
        if let dev = environment["HARBOR_DEV_BACKUP"] { return URL(filePath: dev) }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "harbx"), .json].compactMap(\.self)
        return await panel.begin() == .OK ? panel.url : nil
    }

    /// Puts a file's setup back: the account first, so that nothing changes here when it can't be reached.
    func restore(_ file: BackupFile) async -> BackupOutcome {
        guard let me = active else { return .nothing }
        await flushSettings()
        await center.homeSaving?.value
        let shares = BackupShare.of(file, active: me, profiles: profiles)
        var ok = true, begun = false
        for share in shares {
            guard let p = profiles.first(where: { $0.syncId == share.profile }) else { continue }
            let login = holder(p)
            let ownWatchlist = login == p.syncId ? await vault.stremioKey(login) == nil : false
            do {
                ok = try await vault.restore(share, titles: ownWatchlist, alike: settingsSharers(profiles, of: p.syncId)) && ok
                begun = true
                if !share.addons.isEmpty, login == p.syncId, p != me || allows(.stremioAccount) { try await bring(share.addons, to: login) }
            } catch {
                log.error("a back-up was not restored whole")
                return begun || error is BackupInterrupted ? .partly : .nothing
            }
            let now = await readSettings(p.syncId)
            var changes: [String: JSON?] = [:]
            for (k, v) in share.settings where v != now[k] ?? deviceDefaults[k] ?? .null { changes[k] = .some(v) }
            if !changes.isEmpty { ok = await settingsWriter.write(changes, for: p.syncId, among: profiles) && ok }
            guard !p.isPrimary else { continue }
            for item in Array(share.sealed.map(\.key)).filter(keyFields.contains) + share.signins.keys { await trackers.setSource(p.syncId, item, "own") }
        }
        guard ok else { return .partly }
        for share in shares { share.keep(store: store, secrets: secrets) }
        extras.taste.reread()
        extras.later.reread()
        extras.voyage.reread()
        return .done
    }

    /// Those of the file it doesn't have, after its own.
    private func bring(_ list: [JSON.Object], to login: String) async throws {
        let shelf: AddonShelf = await vault.stremioKey(login).map { StremioShelf(key: $0, api: stremio) } ?? HarborShelf(vault: vault, syncId: login)
        let before = try await shelf.read(), has = Set(before.compactMap(AddonManager.urlOf))
        let missing = list.filter { a in AddonManager.urlOf(a).map { !has.contains($0) } ?? false }
        if !missing.isEmpty { try await shelf.write(before: before, next: before + missing) }
    }

    // MARK: The settings from before the profile had its own

    func canRecoverSettings() async -> Bool {
        guard let p = active else { return false }
        return await SettingsRecovery(settingsWriter).isOffered(to: p.syncId, among: profiles) { [self] in await keyInUse($0) }
    }

    func recoverSettings() async -> Bool {
        guard let p = active else { return false }
        await flushSettings()
        return await SettingsRecovery(settingsWriter).recover(p.syncId, among: profiles)
    }

    /// Everything is read again, as at the profile's first moment.
    func startAgain() {
        guard let p = active else { return }
        extras.reminders.turn(to: nil)
        extras.catalogues.again()
        leaveSettings()
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { enter(p) }
    }
}
