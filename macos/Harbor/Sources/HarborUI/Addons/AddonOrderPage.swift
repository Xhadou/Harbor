import HarborKit
import SwiftUI

/// The order of the profile's addons, changed on a copy and written when Save is pressed (organize/page.tsx).
struct AddonOrderPage: View {
    let model: AppModel
    let active: Bool
    @State private var baseline: [JSON.Object] = []
    @State private var list: [JSON.Object] = []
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
    private var dirty: Bool { list.map(AddonManager.urlOf) != baseline.map(AddonManager.urlOf) }
    private var saving: Bool { if case .saving = phase { true } else { false } }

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
                        HStack(alignment: .top, spacing: 40) {
                            section.frame(maxWidth: 760)
                            hints.frame(width: 280)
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
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { (baseline, list, phase) = (found, found, .ready) }
    }

    // MARK: Saving

    private func save() {
        guard dirty, phase == .ready else { return }
        notice = nil
        let (before, next, secrets, profile) = (baseline, list, model.secrets, profile)
        Task {
            guard let shelf = await model.addonShelf() else { return }
            do throws(AddonOrder.Failure) {
                try await AddonOrder.save(shelf, baseline: before, next: next, step: { step in
                    await MainActor.run { withAnimation(Motion.quick) { phase = .saving(Self.words(step)) } }
                }, backUp: { AddonOrder.backUp(before, secrets, profile, now: Date()) })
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
                .popover(isPresented: $showsBackups, arrowEdge: .bottom) { backupList }
            Button(action: save) { if case .saving(let s) = phase { Text(s).contentTransition(.opacity) } else { Text(tr("Save order")) } }
                .buttonStyle(PillButton(on: true, large: true)).disabled(!dirty || phase != .ready).opacity(dirty ? 1 : 0.45)
                .spot("save", on: dirty && phase == .ready, radius: 22, press: save)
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
                VStack(spacing: 0) { ForEach(Array(list.enumerated()), id: \.element) { i, a in row(i, a) } }.disabled(saving).padding(.horizontal, -14)
            }
        }
    }

    private func row(_ i: Int, _ a: JSON.Object) -> some View {
        let url = AddonManager.urlOf(a) ?? "", held = dragging?.url == url
        return HStack(spacing: 14) {
            Text(verbatim: "\(i + 1)").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 22).contentTransition(.numericText())
            Image(systemName: "line.3.horizontal").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkSubtle).frame(width: 28, height: height).contentShape(Rectangle())
                .help(tr("Drag to reorder")).pointerStyle(held ? .grabActive : .grabIdle)
                .gesture(drag(url))
            AddonMark(addon: a, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(AddonManager.nameOf(a)).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(verbatim: URL(string: url)?.host() ?? "").font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            step("arrow.up.to.line", tr("Move to top"), "top", i, 0)
            step("arrow.up", tr("Move up"), "up", i, i - 1)
            step("arrow.down", tr("Move down"), "down", i, i + 1)
        }
        .padding(.horizontal, 14).frame(height: height)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated).opacity(held ? 1 : 0))
        .shadow(color: .black.opacity(held ? 0.4 : 0), radius: 16, y: 8)
        .scaleEffect(held ? 1.015 : 1)
        .offset(y: held ? dragging?.offset ?? 0 : 0)
        .zIndex(held ? 1 : 0)
    }

    private func step(_ symbol: String, _ label: String, _ id: String, _ i: Int, _ to: Int) -> some View {
        let can = !saving && i != to && list.indices.contains(to), go = { move(i, to) }
        return SettingIcon(symbol: symbol, label: label, action: go).disabled(!can).opacity(can ? 1 : 0.3)
            .spot("\(id).\(AddonManager.urlOf(list[i]) ?? "")", on: can, radius: 12, press: go)
    }

    private func move(_ from: Int, _ to: Int) {
        withAnimation(Motion.pick(Motion.liftOut, reduce: model.reduceMotion)) { list = AddonOrder.move(list, from: from, to: to) }
    }

    /// The row follows the pointer; the others make way as it passes them.
    private func drag(_ url: String) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { g in
                guard phase == .ready, let now = list.firstIndex(where: { AddonManager.urlOf($0) == url }) else { return }
                let from = dragging?.url == url ? dragging!.from : now
                let to = max(0, min(list.count - 1, from + Int((g.translation.height / height).rounded())))
                if to != now { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { list = AddonOrder.move(list, from: now, to: to) } }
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
