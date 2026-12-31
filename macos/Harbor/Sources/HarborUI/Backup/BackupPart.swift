import HarborKit
import SwiftUI

/// Settings › Advanced › Backup & restore (backup-row.tsx).
struct BackupPart: View {
    let model: AppModel
    @State private var saved = false
    @State private var busy = false

    @State private var earlier = false
    @State private var bringing = false

    var body: some View {
        SettingLines {
            if earlier {
                SettingLine(id: "backup.recover", title: tr("Restore previous settings"),
                            desc: tr("Updating separated settings per profile, which may have reset your theme and keys. Harbor still has your old setup saved. Bring it back on this profile, then reload."), press: recover) {
                    Button(bringing ? tr("Restoring...") : tr("Restore"), action: recover).buttonStyle(.settingMain).disabled(bringing)
                }
                .transition(.opacity)
            }
            SettingLine(id: "backup.export", title: tr("Export your setup"),
                        desc: tr("Choose which parts of your setup to save in one backup file. Your Stremio sign-in is excluded."), press: export) {
                Button(action: export) {
                    Label(saved ? tr("Saved") : tr("Export"), systemImage: saved ? "checkmark" : "square.and.arrow.down").contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.settingMain).disabled(busy)
            }
            SettingLine(id: "backup.restore", title: tr("Restore from a backup"),
                        desc: tr("Choose a Harbor backup and review what it contains before restoring. Your Stremio sign-in stays on this device."), press: restore) {
                Button(tr("Restore"), action: restore).buttonStyle(.setting).disabled(busy)
            }
        }
        .animation(Motion.quick, value: saved)
        .task(id: model.active?.syncId) {
            let offered = await model.canRecoverSettings()
            withAnimation(Motion.quick) { earlier = offered }
        }
    }

    private func recover() {
        guard !bringing else { return }
        bringing = true
        Task {
            if await model.recoverSettings() { model.startAgain() } else { model.center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true) }
            bringing = false
        }
    }

    private func export() {
        guard !busy else { return }
        busy = true
        let model = model
        Task {
            defer { busy = false }
            guard let entries = try? await model.backupEntries() else { return model.center.say(tr("Could not build the backup file."), bad: true) }
            model.center.ask { close in
                ExportDialog(name: model.active?.name ?? "", parts: BackupFile.parts(entries), go: { wanted, passphrase in
                    do {
                        guard try await model.saveBackup(entries, wanted: wanted, passphrase: passphrase) else { return }
                        saved = true
                        Task { try? await Task.sleep(for: .seconds(1.6)); saved = false }
                    } catch { model.center.say(tr("Could not build the backup file."), bad: true) }
                }, close: close)
            }
        }
    }

    private func restore() {
        guard !busy else { return }
        busy = true
        let model = model
        Task {
            defer { busy = false }
            guard let from = await model.pickBackup() else { return }
            guard let text = await Task.detached(operation: { try? String(contentsOf: from, encoding: .utf8) }).value else {
                return model.center.say(tr("Could not read that file."), bad: true)
            }
            do throws(BackupFile.Problem) {
                let file = try BackupFile(parsing: text)
                model.center.ask(letsGo: false) { close in RestoreDialog(model: model, file: file, close: close) }
            } catch { model.center.say(tr(error.rawValue), bad: true) }
        }
    }
}

/// Which parts go into the file. Sign-ins and keys are left out until they are ticked, and then sealed.
private struct ExportDialog: View {
    let name: String
    let parts: [BackupSection]
    let go: ([BackupSection], String?) async -> Void
    let close: () -> Void
    @State private var picked: Set<BackupSection>
    @State private var passphrase = ""
    @State private var again = ""
    @State private var lit: Int?
    @State private var tall: CGFloat = 400
    @State private var busy = false
    @FocusState private var onList: Bool
    @FocusState private var typing: Bool
    @FocusState private var typingAgain: Bool

    init(name: String, parts: [BackupSection], go: @escaping ([BackupSection], String?) async -> Void, close: @escaping () -> Void) {
        self.name = name; self.parts = parts; self.go = go; self.close = close
        _picked = State(initialValue: Set(parts.filter { !$0.secret }))
    }

    @Environment(\.layoutDirection) private var direction
    private var leftToRight: Bool { direction == .leftToRight }
    private var sealing: Bool { picked.contains(where: \.secret) }
    /// Something of these is there, and none of it goes along.
    private var left: Bool { let kept: Set<BackupSection> = [.addons, .webhooks]; return !kept.isDisjoint(with: parts) && kept.isDisjoint(with: picked) }
    private var tooShort: Bool { passphrase.utf16.count < SealedEntries.shortest }
    private var ready: Bool { !picked.isEmpty && !busy && (!sealing || (!tooShort && again == passphrase)) }
    private var problem: String? {
        if !again.isEmpty, again != passphrase { return tr("The two passphrases are not the same.") }
        return !passphrase.isEmpty && tooShort ? tr("Use at least {n} characters.", ["n": SealedEntries.shortest]) : nil
    }

    var body: some View {
        let all = picked.count == parts.count
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("What should the backup include?"),
                       text: tr("Choose the sections to save in one file. Your Stremio sign-in is excluded.") + " " + tr("This file holds {name}'s setup.", ["name": name]))
            HStack {
                Button(all ? tr("Deselect all") : tr("Select all")) { withAnimation(Motion.quick) { picked = all ? [] : Set(parts) } }.buttonStyle(QuietButtonStyle())
                Spacer()
                Text(tr("{n} of {total} chosen", ["n": picked.count, "total": parts.count])).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkSubtle)
                    .contentTransition(.numericText())
            }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(stride(from: 0, to: parts.count, by: 2)), id: \.self) { i in
                            HStack(spacing: 8) {
                                part(i)
                                if i + 1 < parts.count { part(i + 1) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { tall = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(tall, 400))
                .focusable().focused($onList).focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                    let by = [.upArrow: -2, .downArrow: 2, .leftArrow: leftToRight ? -1 : 1, .rightArrow: leftToRight ? 1 : -1][press.key] ?? 0
                    let next = lit.map { $0 + by } ?? 0
                    if parts.indices.contains(next) { lit = next; withAnimation(Motion.quick) { reader.scrollTo(next) } } else if next >= parts.count, sealing { typing = true }
                    return .handled
                }
                .onKeyPress(.space) { lit.map(flip); return .handled }
            }
            if left {
                Text(tr("Addons and webhooks aren't included, because their addresses can hold private keys. Choose them to save them with a passphrase."))
                    .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            if sealing {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("Sign-ins and keys are sealed in the file with a passphrase. Restoring them needs the same passphrase; nothing can recover it if it is lost."))
                        .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        SettingField(placeholder: tr("Passphrase"), text: $passphrase, secure: true, width: 346, focus: $typing, submit: { typingAgain = true })
                        SettingField(placeholder: tr("Passphrase again"), text: $again, secure: true, width: 346, focus: $typingAgain, submit: send)
                    }
                    if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.danger).transition(.opacity) }
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(busy ? tr("Working…") : tr("Export {n} sections", ["n": picked.count]), action: send).buttonStyle(.settingMain).disabled(!ready)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 700)
        .animation(Motion.quick, value: sealing)
        .animation(Motion.quick, value: left)
        .animation(Motion.quick, value: problem)
        .task { onList = true; try? await Task.sleep(for: .milliseconds(120)); onList = true }
    }

    private func part(_ i: Int) -> some View {
        let s = parts[i], on = picked.contains(s)
        return Button { flip(i) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 17)).foregroundStyle(on ? Theme.ink : Theme.inkSubtle)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(tr(s.label)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                        if s.secret {
                            Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Theme.danger).accessibilityLabel(tr("contains login credentials"))
                        }
                    }
                    Text(tr(s.about)).font(.system(size: 12)).foregroundStyle(Theme.inkMuted).lineSpacing(1).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.elevated.opacity(lit == i && onList ? 1 : on ? 0.6 : 0), in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .id(i)
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }

    private func flip(_ i: Int) {
        lit = i
        withAnimation(Motion.quick) { _ = picked.contains(parts[i]) ? picked.remove(parts[i]) : picked.insert(parts[i]).memberAfterInsert }
    }

    private func send() {
        guard ready else { return }
        busy = true
        Task {
            await go(parts.filter(picked.contains), sealing ? passphrase : nil)
            close()
        }
    }
}

/// What a file has in it, before any of it is restored.
private struct RestoreDialog: View {
    let model: AppModel
    let file: BackupFile
    let close: () -> Void
    @State private var passphrase = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool

    private var when: String {
        file.savedAt.map { $0.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: model.language))) } ?? tr("an unknown date")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr("Restore this backup?"),
                       text: tr("This file restores its {n} saved entries and replaces only those parts of your setup. Anything it does not contain stays exactly as it is.", ["n": file.data.count]))
            Flow(spacing: 6) {
                ForEach(file.sections ?? BackupSection.allCases, id: \.self) { Tag(text: tr($0.label)) }
            }
            if file.sealed != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text(file.sections?.contains(.addons) == true
                        ? tr("Its sign-ins, keys and addons are sealed with a passphrase. Enter it to restore them too, or restore everything else without them.")
                        : tr("Its sign-ins and keys are sealed with a passphrase. Enter it to restore them too, or restore everything else without them."))
                        .font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    SettingField(placeholder: tr("Passphrase"), text: $passphrase, secure: true, width: 560, focus: $typing, submit: { if !passphrase.isEmpty { go(passphrase) } })
                }
            }
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            VStack(alignment: .leading, spacing: 6) {
                if let s = file.sections, s.contains(.iptv), !s.contains(.iptvCredentials) { Text(tr("Xtream credentials were left out of this backup.")) }
                Text(tr("Saved {when} from Harbor {app}. Your Stremio sign-in stays as is.", ["when": when, "app": file.app]))
            }
            .font(.system(size: 13)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).disabled(busy).keyboardShortcut(.cancelAction)
                if file.sealed != nil {
                    Button(tr("Restore without sign-ins")) { go(nil) }.buttonStyle(.setting).disabled(busy)
                    Button(busy ? tr("Restoring...") : tr("Restore with sign-ins")) { go(passphrase) }.buttonStyle(.settingMain).disabled(busy || passphrase.isEmpty)
                } else {
                    Button(busy ? tr("Restoring...") : tr("Restore and reload")) { go(nil) }.buttonStyle(.settingMain).disabled(busy).keyboardShortcut(.defaultAction)
                }
            }
        }
        .frame(width: 560)
        .animation(Motion.quick, value: error)
        .task { typing = true; try? await Task.sleep(for: .milliseconds(120)); typing = true }
    }

    /// `secret` opens the sealed sign-ins; nil restores everything else.
    private func go(_ secret: String?) {
        guard !busy else { return }
        busy = true
        error = nil
        let file = file
        Task {
            defer { busy = false }
            var open = file
            if let secret {
                guard let with = try? await Task.detached(priority: .userInitiated, operation: { try file.opened(secret) }).value else {
                    error = tr("That passphrase does not open this backup's sign-ins.")
                    return
                }
                open = with
            }
            switch await model.restore(open) {
            case .done: close(); model.startAgain()
            case .nothing: error = tr("Couldn't reach Harbor. Check your connection and try again.")
            case .partly: error = tr("Restore did not finish. Some settings may already have changed. Free some storage, then try again.")
            }
        }
    }
}
