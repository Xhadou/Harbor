import HarborKit
import SwiftUI

/// The order of the profile's addons, changed on a copy and written when Save is pressed (organize/page.tsx).
struct AddonOrderPage: View {
    let model: AppModel
    let active: Bool
    @State private var baseline: [JSON.Object] = []
    @State private var list: [JSON.Object] = []
    /// Those on this Mac alone, in an order of their own.
    @State private var hereBefore: [JSON.Object] = []
    @State private var here: [JSON.Object] = []
    /// What going over to the account is at, while it lasts.
    @State private var moving: String?
    @State private var phase = Phase.loading
    @State private var notice: Notice?
    @State private var backups: [AddonOrder.Backup] = []
    @State private var showsBackups = false
    @State private var dragging: (url: String, from: Int, offset: CGFloat)?
    @State private var stremio = true
    @State private var keys = SpotKeys()
    @FocusState private var focused: Bool

    private enum Phase: Equatable { case loading, unreachable, ready, saving(String) }
    private struct Notice: Equatable { var text: String; var bad = true; var retry = false; var reload = false }
    private let height: CGFloat = 64

    private var profile: String { model.active?.syncId ?? "" }
    private enum Part { case account, here }
    /// The hints go below the list where both would be squeezed.
    @State private var narrow = false
    private var accountDirty: Bool { list.map(AddonManager.urlOf) != baseline.map(AddonManager.urlOf) }
    private var hereDirty: Bool { here.map(AddonManager.urlOf) != hereBefore.map(AddonManager.urlOf) }
    private var dirty: Bool { accountDirty || hereDirty }
    private var saving: Bool { if case .saving = phase { true } else { moving != nil } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 24) {
                    PageHeading(title: tr("Organize addons"), note: tr("This order drives your catalog rows and the default stream order. A stream priority set in Settings overrides it for streams."), under: true) {
                        if phase != .unreachable { tools }
                    }
                    if let notice { said(notice).padding(.horizontal, Theme.pageInset).transition(.opacity) }
                    if phase == .unreachable {
                        PageNote(symbol: "wifi.slash", title: tr("Couldn't load your Stremio collection. Nothing can be reordered safely without it."), text: "", action: (tr("Try again"), { Task { await load() } }))
                    } else {
                        (narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 40)) : AnyLayout(HStackLayout(alignment: .top, spacing: 40))) {
                            VStack(alignment: .leading, spacing: 40) {
                                section
                                if !here.isEmpty { hereSection.transition(.opacity) }
                            }
                            .frame(maxWidth: 760)
                            hints.frame(maxWidth: narrow ? .infinity : 280, alignment: .leading)
                        }
                        .padding(.horizontal, Theme.pageInset)
                    }
                }
                .padding(.bottom, 72)
            }
            .onAppear { keys.moved = { id in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { proxy.scrollTo(id) } } }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(Theme.canvas)
        .onGeometryChange(for: Bool.self) { $0.size.width < 860 } action: { narrow = $0 }
        .onChange(of: saving) { _, on in Chrome.shared.holdsBack = on }.onDisappear { Chrome.shared.holdsBack = false }
        .holdsKeys($focused, when: active && !showsBackups, model: model)
        .spotKeys(keys, back: { if !saving { model.back() } })
        .animation(Motion.pick(Motion.quick, reduce: model.reduceMotion), value: notice)
        .task { await load() }
    }

    private func load() async {
        backups = AddonOrder.backups(model.secrets, profile)
        withAnimation(Motion.quick) { phase = .loading; notice = nil }
        guard let shelf = await model.addonShelf(), let found = try? await shelf.read() else { return withAnimation(Motion.quick) { phase = .unreachable } }
        stremio = shelf.stremio
        let alone = model.addonsHere(besides: found)
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { (baseline, list, hereBefore, here, phase) = (found, found, alone, alone, .ready) }
    }

    // MARK: Saving

    private func save() {
        guard dirty, phase == .ready, moving == nil else { return }
        notice = nil
        if !accountDirty {
            keepHereOrder()
            model.say(tr("Addon order saved on this device"), "checkmark")
            return model.back()
        }
        let (before, next, secrets, profile) = (baseline, list, model.secrets, profile)
        Task {
            guard let shelf = await model.addonShelf() else { return }
            do throws(AddonOrder.Failure) {
                try await AddonOrder.save(shelf, baseline: before, next: next, step: { step in
                    await MainActor.run { withAnimation(Motion.quick) { phase = .saving(Self.words(step)) } }
                }, backUp: { AddonOrder.backUp(before, secrets, profile, now: Date()) })
                keepHereOrder()
                await model.readShelf()
                model.refreshHome()
                model.say(stremio ? tr("Addon order synced to your Stremio account") : tr("Saved"), "checkmark")
                model.back()
            } catch {
                backups = AddonOrder.backups(secrets, profile)
                withAnimation(Motion.quick) { phase = .ready; notice = Self.notice(error) }
            }
        }
    }

    private func keepHereOrder() {
        guard hereDirty else { return }
        let next = here
        model.writeHere { AddonOrder.apply($0, next.compactMap(AddonManager.urlOf)) }
    }

    /// Everything on this Mac alone goes to the end of the account's list.
    private func moveAll() {
        guard !dirty, phase == .ready, moving == nil, !here.isEmpty else { return }
        notice = nil
        moving = tr("Checking")
        let (all, secrets, profile, desk) = (here, model.secrets, profile, model.extras.addons)
        Task {
            defer { withAnimation(Motion.quick) { moving = nil } }
            guard let shelf = await model.addonShelf(), shelf.stremio else { return }
            do throws(DeviceAddons.Failure) {
                let m = try await DeviceAddons.move(all, to: shelf, ask: { await desk.read($0) }, step: { step in
                    await MainActor.run { withAnimation(Motion.quick) { moving = Self.words(step) } }
                }, backUp: { AddonOrder.backUp($0, secrets, profile, now: Date()) })
                model.writeHere { _ in m.left }
                await model.readShelf()
                await load()
                notice = Notice(text: Self.moved(m), bad: false)
            } catch {
                backups = AddonOrder.backups(secrets, profile)
                withAnimation(Motion.quick) { notice = Self.notice(error) }
            }
        }
    }

    private static func moved(_ m: DeviceAddons.Moved) -> String {
        let stayed = m.skipped.isEmpty ? nil : tr("Couldn't reach {names}, so they stayed on this device.", ["names": m.skipped.joined(separator: ", ")])
        let went = switch m.count {
        case 0: m.skipped.isEmpty ? tr("Everything here is already in your account.") : nil as String?
        case 1: tr("Moved 1 addon to your Stremio account. It now syncs everywhere you sign in.")
        default: tr("Moved {n} addons to your Stremio account. They now sync everywhere you sign in.", ["n": m.count])
        }
        return [went, stayed].compactMap { $0 }.joined(separator: " ")
    }

    private static func notice(_ f: DeviceAddons.Failure) -> Notice {
        switch f {
        case .unreachable: .init(text: tr("Couldn't reach Stremio to confirm your collection. Nothing was written."), reload: true)
        case .notWritten: .init(text: tr("Stremio didn't confirm the move. Your collection may be unchanged. Reload to see the current state."), reload: true)
        case .unconfirmed: .init(text: tr("Moved, but Harbor couldn't confirm the result. Reload to see the current state."), reload: true)
        }
    }

    private static func words(_ s: AddonOrder.Step) -> String {
        switch s {
        case .checking: tr("Checking")
        case .saving: tr("Saving")
        case .verifying: tr("Verifying")
        }
    }

    private static func notice(_ f: AddonOrder.Failure) -> Notice {
        switch f {
        case .notTheSame: .init(text: tr("Couldn't save: the reordered list failed safety validation. Nothing was written."), reload: true)
        case .unreachable: .init(text: tr("Couldn't reach Stremio to confirm your collection. Nothing was written."), retry: true)
        case .changed: .init(text: tr("Your addon collection changed on another device. Nothing was written."), reload: true)
        case .notWritten: .init(text: tr("Stremio didn't confirm the save. Your collection may be unchanged. Retry will re-check before writing again."), retry: true)
        case .unconfirmed: .init(text: tr("Saved, but Harbor couldn't confirm the new order. Retry to re-check."), retry: true)
        case .otherOrder: .init(text: tr("Stremio reports a different order than was saved."), retry: true, reload: true)
        }
    }

    // MARK: Parts

    private var tools: some View {
        HStack(spacing: 10) {
            Button { showsBackups = true } label: { Label(backups.isEmpty ? tr("Backups") : "\(tr("Backups")) \(backups.count)", systemImage: "clock.arrow.circlepath") }
                .buttonStyle(PillButton(large: true)).spot("backups", radius: 22) { showsBackups = true }
                .panelPopover(isPresented: $showsBackups) { backupList }
            Button(action: save) { if case .saving(let s) = phase { Text(s).contentTransition(.opacity) } else { Text(tr("Save order")) } }
                .buttonStyle(PillButton(on: true, large: true)).disabled(!dirty || phase != .ready || moving != nil).opacity(dirty ? 1 : 0.45)
                .spot("save", on: dirty && phase == .ready && moving == nil, radius: 22, press: save)
        }
    }

    private func said(_ n: Notice) -> some View {
        HStack(spacing: 14) {
            Image(systemName: n.bad ? "exclamationmark.triangle" : "checkmark").foregroundStyle(n.bad ? Theme.danger : Theme.inkMuted)
            Text(n.text).font(.system(size: 13.5)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            if n.retry { Button(tr("Retry"), action: save).buttonStyle(PillButton()).spot("retry", radius: 19, press: save) }
            if n.reload { Button(tr("Reload list")) { Task { await load() } }.buttonStyle(PillButton()).spot("reload", radius: 19) { Task { await load() } } }
        }
        .padding(16).background(Theme.elevated, in: .rect(cornerRadius: Theme.cardRadius)).frame(maxWidth: 1080)
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: 14) {
            AddonHeading(title: stremio ? tr("Your Stremio account") : tr("Your addons"),
                         note: stremio ? tr("This order syncs to every Stremio app signed into this account.") : nil) {
                if phase != .loading { Text(list.count == 1 ? tr("{n} addon", ["n": 1]) : tr("{n} addons", ["n": list.count])).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
            }
            if phase == .loading {
                VStack(spacing: 4) { ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 14).fill(Theme.elevated.opacity(0.45)).frame(height: height) } }
            } else if list.isEmpty {
                Text(tr("No addons are synced to this account yet.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.vertical, 20)
            } else {
                VStack(spacing: 0) { ForEach(Array(list.enumerated()), id: \.element) { i, a in row(i, a, .account) } }.disabled(saving).padding(.horizontal, -14)
            }
        }
    }

    private var hereSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            AddonHeading(title: tr("On this device only"), note: stremio ? tr("These live in Harbor on this computer and never touch your account.") : nil) {
                HStack(spacing: 14) {
                    Text(here.count == 1 ? tr("{n} addon", ["n": 1]) : tr("{n} addons", ["n": here.count])).font(Typeface.body).foregroundStyle(Theme.inkSubtle)
                    // Harbor's own account takes them by itself.
                    if stremio {
                        Button(action: moveAll) { Label(moving ?? tr("Move all to account"), systemImage: "icloud.and.arrow.up").lineLimit(1).fixedSize().contentTransition(.opacity) }
                            .buttonStyle(PillButton(large: true)).disabled(saving || dirty).opacity(dirty ? 0.45 : 1)
                            .help(dirty ? tr("Save or discard your order changes first") : tr("Add every addon below to your Stremio account"))
                            .spot("moveall", on: !saving && !dirty, radius: 22, press: moveAll)
                    }
                }
            }
            VStack(spacing: 0) { ForEach(Array(here.enumerated()), id: \.element) { i, a in row(i, a, .here) } }.disabled(saving).padding(.horizontal, -14)
        }
    }

    private func items(_ p: Part) -> [JSON.Object] { p == .account ? list : here }
    private func put(_ l: [JSON.Object], _ p: Part) { if p == .account { list = l } else { here = l } }

    private func row(_ i: Int, _ a: JSON.Object, _ p: Part) -> some View {
        let url = AddonManager.urlOf(a) ?? "", held = dragging?.url == url
        return HStack(spacing: 14) {
            Text(verbatim: "\(i + 1)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 22).contentTransition(.numericText())
            Image(systemName: "line.3.horizontal").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSubtle).frame(width: 28, height: height).contentShape(Rectangle())
                .help(tr("Drag to reorder")).pointerStyle(held ? .grabActive : .grabIdle)
                .gesture(drag(url, p))
            AddonMark(addon: a, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(AddonManager.nameOf(a)).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: URL(string: url)?.host() ?? "").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            step("arrow.up.to.line", tr("Move to top"), "top", i, 0, p)
            step("arrow.up", tr("Move up"), "up", i, i - 1, p)
            step("arrow.down", tr("Move down"), "down", i, i + 1, p)
        }
        .padding(.horizontal, 14).frame(height: height)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated).opacity(held ? 1 : 0))
        .shadow(color: .black.opacity(held ? 0.4 : 0), radius: 16, y: 8)
        .scaleEffect(held ? 1.015 : 1)
        .offset(y: held ? dragging?.offset ?? 0 : 0)
        .zIndex(held ? 1 : 0)
    }

    private func step(_ symbol: String, _ label: String, _ id: String, _ i: Int, _ to: Int, _ p: Part) -> some View {
        let can = !saving && i != to && items(p).indices.contains(to), go = { move(i, to, p) }
        return SettingIcon(symbol: symbol, label: label, action: go).disabled(!can).opacity(can ? 1 : 0.3)
            .spot("\(id).\(AddonManager.urlOf(items(p)[i]) ?? "")", on: can, radius: 12, press: go)
    }

    private func move(_ from: Int, _ to: Int, _ p: Part) {
        withAnimation(Motion.pick(Motion.liftOut, reduce: model.reduceMotion)) { put(AddonOrder.move(items(p), from: from, to: to), p) }
    }

    /// The row follows the pointer; the others make way as it passes them.
    private func drag(_ url: String, _ p: Part) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .pages)
            .onChanged { g in
                let list = items(p)
                guard phase == .ready, moving == nil, let now = list.firstIndex(where: { AddonManager.urlOf($0) == url }) else { return }
                let from = dragging?.url == url ? dragging!.from : now
                let to = max(0, min(list.count - 1, from + Int((g.translation.height / height).rounded())))
                if to != now { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { put(AddonOrder.move(list, from: now, to: to), p) } }
                dragging = (url, from, g.translation.height - CGFloat(to - from) * height)
            }
            .onEnded { _ in withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { dragging = nil } }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Good to know")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            ForEach([tr("Number 1 answers first when you press Play, unless Settings has a stream priority."), tr("The order also decides which addon's rows win on your Home screen."),
                     tr("Nothing changes until you press Save. Leaving this page discards edits."), tr("The Backups button at the top keeps your last five orders. One click restores any of them."),
                     tr("Harbor double-checks with Stremio after saving, so a half-written order can't slip through.")], id: \.self) { s in
                Text(s).font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
    }

    private var backupList: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("A safety copy of your addon order. One is saved automatically before Harbor writes any change, and you can save one yourself any time. The five most recent are kept."))
                .font(Typeface.body).foregroundStyle(Theme.inkMuted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Button { keep() } label: { Label(tr("Back up current order"), systemImage: "archivebox") }.buttonStyle(PillButton(large: true)).disabled(list.isEmpty || phase != .ready)
            if backups.isEmpty { Text(tr("No backups yet. Press the button above to save your first one.")).font(Typeface.body).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true) }
            ForEach(backups) { b in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(b.at.formatted(.dateTime.month(.abbreviated).day().hour().minute().locale(Locale(identifier: model.language)))) · \(tr("{n} addons", ["n": b.urls.count]))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        let first = b.names.prefix(3).joined(separator: ", ")
                        Text(b.names.count > 3 ? tr("{names} +{n} more", ["names": first, "n": b.names.count - 3]) : first).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button(tr("Restore")) { restore(b) }.buttonStyle(PillButton()).disabled(phase != .ready)
                }
            }
        }
        .padding(20).frame(width: 380)
        .animation(Motion.quick, value: backups)
    }

    private func keep() {
        AddonOrder.backUp(list, model.secrets, profile, now: Date())
        backups = AddonOrder.backups(model.secrets, profile)
        notice = Notice(text: tr("Backed up. The current account order is saved in the Backups panel."), bad: false)
    }

    private func restore(_ b: AddonOrder.Backup) {
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { list = AddonOrder.apply(baseline, b.urls) }
        showsBackups = false
        notice = Notice(text: tr("Backup loaded into the editor. Addons added since stay at the end. Nothing changes until you press Save."), bad: false)
    }
}
